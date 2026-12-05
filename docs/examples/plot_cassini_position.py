"""
Cassini Position Example
========================

Use spiceypy to plot the position of the Cassini spacecraft relative to the
barycenter of Saturn.

Introduces :py:func:`~spiceypy.spiceypy.tkvrsn`,
:py:func:`~spiceypy.spiceypy.furnsh`, :py:func:`~spiceypy.spiceypy.str2et`,
:py:func:`~spiceypy.spiceypy.spkpos` and :py:func:`~spiceypy.spiceypy.kclear`.
"""

# %%
# Setup
# -----
# First import spiceypy and test it out.

import numpy as np
import matplotlib

matplotlib.use("AGG")
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d import Axes3D
from pyscript import display
import spiceypy as spice

# Print out the toolkit version
print(f'SpiceyPy for {spice.tkvrsn("TOOLKIT")} ready!')

# %%
# Load the kernels
# ----------------
# We will need to load some kernels. If you are running this example outside
# of this browser page, you will need to download the following kernels from
# the NAIF servers via the links provided. After the kernels have been
# downloaded, you can define a meta kernel file or simply provide the paths
# directly to the :py:func:`spiceypy.furnsh <spiceypy.spiceypy.furnsh>` method.
# For more on defining meta kernels in spice, please consult the `Kernel
# Required Reading
# <https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/req/kernel.html>`_.
#
# - `naif0009.tls <https://naif.jpl.nasa.gov/pub/naif/generic_kernels/lsk/a_old_versions/naif0009.tls>`_
# - `cas00084.tsc <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/sclk/cas00084.tsc>`_
# - `cpck05Mar2004.tpc <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/pck/cpck05Mar2004.tpc>`_
# - `cas_v37.tf <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/fk/release.11/cas_v37.tf>`_
# - `cas_iss_v09.ti <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/ik/release.11/cas_iss_v09.ti>`_
# - `030201AP_SK_SM546_T45.bsp <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/spk/030201AP_SK_SM546_T45.bsp>`_
# - `020514_SE_SAT105.bsp <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/spk/020514_SE_SAT105.bsp>`_
# - `981005_PLTEPH-DE405S.bsp <https://naif.jpl.nasa.gov/pub/naif/CASSINI/kernels/spk/981005_PLTEPH-DE405S.bsp>`_

# the kernels with "_s" postfixes are subset from the NAIF hosted versions to make this page load faster
spice.furnsh(
    [
        "cassini_position/lsk/naif0008.tls",
        "cassini_position/sclk/cas00084.tsc",
        "cassini_position/pck/cpck05Mar2004.tpc",
        "cassini_position/fk/cas_v37.tf",
        "cassini_position/ik/cas_iss_v09.ti",
        "cassini_position/spk/020514_SE_SAT105_s.bsp",
        "cassini_position/spk/981005_PLTEPH-DE405S_s.bsp",
        "cassini_position/spk/030201AP_SK_SM546_T45_s.bsp",
    ]
)
print(f'Loaded {spice.ktotal("ALL")} kernels')

# %%
# Pick the times
# --------------
# We are going to get positions between these two dates.

etOne = spice.str2et("Jun 20, 2004")
etTwo = spice.str2et("Dec 1, 2005")
print(f"ET One: {etOne}, ET Two: {etTwo}")

# %%
# Get times for 4000 steps.

step = 4000
times = [x * (etTwo - etOne) / step + etOne for x in range(step)]

# check first few times:
print(times[0:3])

# %%
# Get the positions
# -----------------
# Check the documentation on :py:func:`~spiceypy.spiceypy.spkpos` before
# continuing.

help(spice.spkpos)

# %%
# Run :py:func:`~spiceypy.spiceypy.spkpos` as a vectorized function.

positions, lightTimes = spice.spkpos(
    "Cassini", times, "J2000", "NONE", "SATURN BARYCENTER"
)

# Positions is a Nx3 vector of XYZ positions
print("Positions: ")
print(positions[0])

# Light times is a N vector of time
print("Light Times: ")
print(lightTimes[0])

# %%
# Clean up the kernel pool, not important for this example, but good practice.

spice.kclear()

# %%
# Plot the positions
# ------------------
# We will use matplotlib's 3D plotting to visualize Cassini's coordinates. We
# first transpose the positions array for easier indexing in the plot.

positions = (
    positions.T
)  # positions is shaped (4000, 3), let's transpose to (3, 4000) for easier indexing
fig = plt.figure(figsize=(9, 9))
ax = fig.add_subplot(111, projection="3d")
ax.plot(positions[0], positions[1], positions[2])
plt.title("SpiceyPy Cassini Position Example from Jun 20, 2004 to Dec 1, 2005")
display(fig, target="mpl_cassini", append=False)
