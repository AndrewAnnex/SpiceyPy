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

cdef extern from "SpiceUsr.h" nogil:
    ctypedef char SpiceChar
    ctypedef int SpiceInt
    ctypedef double SpiceDouble
    ctypedef const char ConstSpiceChar
    ctypedef const int ConstSpiceInt
    ctypedef const double ConstSpiceDouble

    # Bool
    ctypedef int SpiceBoolean
    ctypedef const SpiceBoolean ConstSpiceBoolean

    cdef const int SPICEFALSE = 0
    cdef const int SPICETRUE = 1

    # Cells. The layout comes from SpiceCel.h; cyice only passes whole cells to
    # CSPICE, which reads and updates them, so no fields are listed. They match
    # the ctypes SpiceCell in spiceypy.utils.support_types, whose size cyice
    # checks on import.
    ctypedef struct SpiceCell:
        pass

    # DLA and DSK descriptors. The layouts come from SpiceDLA.h and SpiceDSK.h;
    # cyice only passes whole descriptors, so no fields are listed. They match
    # the ctypes SpiceDLADescr and SpiceDSKDescr in spiceypy.utils.support_types,
    # whose sizes cyice checks on import.
    ctypedef struct SpiceDLADescr:
        pass

    ctypedef const SpiceDLADescr ConstSpiceDLADescr

    ctypedef struct SpiceDSKDescr:
        pass

    # sizes of the dskxsi_c dc and ic outputs
    enum:
        SPICE_DSKXSI_DCSIZE
        SPICE_DSKXSI_ICSIZE

    # A

    cdef void azlcpo_c(ConstSpiceChar    * method,
                       ConstSpiceChar    * target,
                       SpiceDouble         et,
                       ConstSpiceChar    * abcorr,
                       SpiceBoolean        azccw,
                       SpiceBoolean        elplsz,
                       ConstSpiceDouble[3] obspos,
                       ConstSpiceChar    * obsctr,
                       ConstSpiceChar    * obsref,
                       SpiceDouble[6]      azlsta,
                       SpiceDouble       * lt)

    cdef void azlrec_c(SpiceDouble    range,
                       SpiceDouble    az,
                       SpiceDouble    el,
                       SpiceBoolean   azccw,
                       SpiceBoolean   elplsz,
                       SpiceDouble[3] rectan)

    # B
    cdef SpiceDouble b1900_c()

    cdef SpiceDouble b1950_c()

    cdef void bodc2n_c(SpiceInt        code,
                       SpiceInt        namelen,
                       SpiceChar     * name,
                       SpiceBoolean  * found)

    cdef SpiceBoolean bodfnd_c(SpiceInt         body,
                               ConstSpiceChar * item)

    cdef void bodn2c_c(ConstSpiceChar * name,
                       SpiceInt       * code,
                       SpiceBoolean   * found)

    cdef void bodvrd_c(ConstSpiceChar * body,
                       ConstSpiceChar * item,
                       SpiceInt         maxn,
                       SpiceInt       * dim,
                       SpiceDouble    * values)

    #C

    cdef void cidfrm_c(SpiceInt        cent,
                       SpiceInt        lenout,
                       SpiceInt      * frcode,
                       SpiceChar     * frname,
                       SpiceBoolean  * found)

    cdef void ckcov_c(ConstSpiceChar * ck,
                      SpiceInt         idcode,
                      SpiceBoolean     needav,
                      ConstSpiceChar * level,
                      SpiceDouble      tol,
                      ConstSpiceChar * timsys,
                      SpiceCell      * cover)

    cdef void ckgp_c(SpiceInt            inst,
                     SpiceDouble         sclkdp,
                     SpiceDouble         tol,
                     ConstSpiceChar    * ref,
                     SpiceDouble[3][3]   cmat,
                     SpiceDouble       * clkout,
                     SpiceBoolean      * found)


    cdef void ckgpav_c(SpiceInt            inst,
                       SpiceDouble         sclkdp,
                       SpiceDouble         tol,
                       ConstSpiceChar    * ref,
                       SpiceDouble[3][3]   cmat,
                       SpiceDouble[3]      av,
                       SpiceDouble       * clkout,
                       SpiceBoolean      * found)

    cdef void ckobj_c(ConstSpiceChar * ck,
                      SpiceCell      * ids)

    cdef SpiceDouble clight_c()

    cdef void cnmfrm_c(ConstSpiceChar * cname,
                       SpiceInt         lenout,
                       SpiceInt       * frcode,
                       SpiceChar      * frname,
                       SpiceBoolean   * found)

    cdef void conics_c(ConstSpiceDouble[8]  elts,
                       SpiceDouble          et,
                       SpiceDouble[6]       state)

    cdef void convrt_c(SpiceDouble      x,
                       ConstSpiceChar * inunit,
                       ConstSpiceChar * outunit,
                       SpiceDouble    * y)

    cdef void cyllat_c(SpiceDouble    r,
                       SpiceDouble    clon,
                       SpiceDouble    z,
                       SpiceDouble *  radius,
                       SpiceDouble *  lon,
                       SpiceDouble *  lat)

    cdef void cylrec_c(SpiceDouble    r,
                       SpiceDouble    clon,
                       SpiceDouble    z,
                       SpiceDouble[3] rectan)

    cdef void cylsph_c(SpiceDouble    r,
                       SpiceDouble    clon,
                       SpiceDouble    z,
                       SpiceDouble *  radius,
                       SpiceDouble *  colat,
                       SpiceDouble *  slon)

    #D
    # deltet

    cdef void deltet_c(SpiceDouble      epoch,
                       ConstSpiceChar * eptype,
                       SpiceDouble    * delta)

    cdef SpiceDouble dpr_c()

    cdef void dskobj_c(ConstSpiceChar * dsk,
                       SpiceCell      * bodids)

    cdef void dskp02_c(SpiceInt             handle,
                       ConstSpiceDLADescr * dladsc,
                       SpiceInt             start,
                       SpiceInt             room,
                       SpiceInt           * n,
                       void               * plates)

    cdef void dsksrf_c(ConstSpiceChar * dsk,
                       SpiceInt         bodyid,
                       SpiceCell      * srfids)

    cdef void dskv02_c(SpiceInt             handle,
                       ConstSpiceDLADescr * dladsc,
                       SpiceInt             start,
                       SpiceInt             room,
                       SpiceInt           * n,
                       void               * vrtces)

    cdef void dskxsi_c(SpiceBoolean         pri,
                       ConstSpiceChar     * target,
                       SpiceInt             nsurf,
                       ConstSpiceInt      * srflst,
                       SpiceDouble          et,
                       ConstSpiceChar     * fixref,
                       ConstSpiceDouble[3]  vertex,
                       ConstSpiceDouble[3]  raydir,
                       SpiceInt             maxd,
                       SpiceInt             maxi,
                       SpiceDouble[3]       xpt,
                       SpiceInt           * handle,
                       SpiceDLADescr      * dladsc,
                       SpiceDSKDescr      * dskdsc,
                       SpiceDouble        * dc,
                       SpiceInt           * ic,
                       SpiceBoolean       * found)

    cdef void dskxv_c(SpiceBoolean       pri,
                      ConstSpiceChar   * target,
                      SpiceInt           nsurf,
                      ConstSpiceInt    * srflst,
                      SpiceDouble        et,
                      ConstSpiceChar   * fixref,
                      SpiceInt           nrays,
                      const void       * vtxarr,
                      const void       * dirarr,
                      void             * xptarr,
                      SpiceBoolean     * fndarr)

    cdef void dskz02_c(SpiceInt             handle,
                       ConstSpiceDLADescr * dladsc,
                       SpiceInt           * nv,
                       SpiceInt           * np)

    #E

    cdef void et2lst_c(SpiceDouble        et,
                       SpiceInt           body,
                       SpiceDouble        lon,
                       ConstSpiceChar   * type,
                       SpiceInt           timlen,
                       SpiceInt           ampmlen,
                       SpiceInt         * hr,
                       SpiceInt         * mn,
                       SpiceInt         * sc,
                       SpiceChar        * time,
                       SpiceChar        * ampm )

    cdef void et2utc_c(SpiceDouble      et,
                       ConstSpiceChar * format,
                       SpiceInt         prec,
                       SpiceInt         lenout,
                       SpiceChar      * utcstr)

    cdef void etcal_c(SpiceDouble   et,
                      SpiceInt      callen,
                      SpiceChar   * calstr)

    cdef void evsgp4_c(SpiceDouble            et,
                       ConstSpiceDouble[8]    geophs,
                       ConstSpiceDouble[10]   elems,
                       SpiceDouble[6]         state)

    #F
    cdef SpiceBoolean failed_c()

    cdef void fovray_c(ConstSpiceChar   *  inst,
                       ConstSpiceDouble[3] raydir,
                       ConstSpiceChar   *  rframe,
                       ConstSpiceChar   *  abcorr,
                       ConstSpiceChar   *  obsrvr,
                       SpiceDouble      *  et,
                       SpiceBoolean     *  visibl)

    cdef void fovtrg_c(ConstSpiceChar   * inst,
                       ConstSpiceChar   * target,
                       ConstSpiceChar   * tshape,
                       ConstSpiceChar   * tframe,
                       ConstSpiceChar   * abcorr,
                       ConstSpiceChar   * obsrvr,
                       SpiceDouble      * et,
                       SpiceBoolean     * visibl)


    cdef void furnsh_c(ConstSpiceChar * file)

    #G

    cdef void gcpool_c(ConstSpiceChar * name,
                       SpiceInt         start,
                       SpiceInt         room,
                       SpiceInt         lenout,
                       SpiceInt       * n,
                       void           * cvals,
                       SpiceBoolean   * found)

    cdef void gdpool_c(ConstSpiceChar * name,
                       SpiceInt         start,
                       SpiceInt         room,
                       SpiceInt       * n,
                       SpiceDouble    * values,
                       SpiceBoolean   * found)

    cdef void georec_c(SpiceDouble    lon,
                       SpiceDouble    lat,
                       SpiceDouble    alt,
                       SpiceDouble    re,
                       SpiceDouble    f,
                       SpiceDouble[3] rectan)

    cdef void getelm_c(SpiceInt      frstyr,
                       SpiceInt      lineln,
                       const void  * lines,
                       SpiceDouble * epoch,
                       SpiceDouble * elems)

    cdef void getfov_c(SpiceInt         instid,
                       SpiceInt         room,
                       SpiceInt         shapelen,
                       SpiceInt         framelen,
                       SpiceChar      * shape,
                       SpiceChar      * frame,
                       SpiceDouble[3]   bsight,
                       SpiceInt       * n,
                       void           * bounds)

    cdef void getfvn_c(ConstSpiceChar * inst,
                       SpiceInt         room,
                       SpiceInt         shalen,
                       SpiceInt         fralen,
                       SpiceChar      * shape,
                       SpiceChar      * frame,
                       SpiceDouble[3]   bsight,
                       SpiceInt       * n,
                       void           * bounds)

    cdef void getmsg_c(ConstSpiceChar * option,
                       SpiceInt         msglen,
                       SpiceChar      * msg)

    cdef void gfdist_c(ConstSpiceChar * target,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       ConstSpiceChar * relate,
                       SpiceDouble      refval,
                       SpiceDouble      adjust,
                       SpiceDouble      step,
                       SpiceInt         nintvls,
                       SpiceCell      * cnfine,
                       SpiceCell      * result)

    cdef void gfilum_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * angtyp,
                       ConstSpiceChar      * target,
                       ConstSpiceChar      * illumn,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceDouble[3]   spoint,
                       ConstSpiceChar      * relate,
                       SpiceDouble           refval,
                       SpiceDouble           adjust,
                       SpiceDouble           step,
                       SpiceInt              nintvls,
                       SpiceCell           * cnfine,
                       SpiceCell           * result)

    cdef void gfoclt_c(ConstSpiceChar * occtyp,
                       ConstSpiceChar * front,
                       ConstSpiceChar * fshape,
                       ConstSpiceChar * fframe,
                       ConstSpiceChar * back,
                       ConstSpiceChar * bshape,
                       ConstSpiceChar * bframe,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       SpiceDouble      step,
                       SpiceCell      * cnfine,
                       SpiceCell      * result)

    cdef void gfpa_c(ConstSpiceChar * target,
                     ConstSpiceChar * illmin,
                     ConstSpiceChar * abcorr,
                     ConstSpiceChar * obsrvr,
                     ConstSpiceChar * relate,
                     SpiceDouble      refval,
                     SpiceDouble      adjust,
                     SpiceDouble      step,
                     SpiceInt         nintvls,
                     SpiceCell      * cnfine,
                     SpiceCell      * result)

    cdef void gfposc_c(ConstSpiceChar * target,
                       ConstSpiceChar * inframe,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       ConstSpiceChar * crdsys,
                       ConstSpiceChar * coord,
                       ConstSpiceChar * relate,
                       SpiceDouble      refval,
                       SpiceDouble      adjust,
                       SpiceDouble      step,
                       SpiceInt         nintvls,
                       SpiceCell      * cnfine,
                       SpiceCell      * result)

    cdef void gfrfov_c(ConstSpiceChar      * inst,
                       ConstSpiceDouble[3]   raydir,
                       ConstSpiceChar      * rframe,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       SpiceDouble           step,
                       SpiceCell           * cnfine,
                       SpiceCell           * result)

    cdef void gfrr_c(ConstSpiceChar * target,
                     ConstSpiceChar * abcorr,
                     ConstSpiceChar * obsrvr,
                     ConstSpiceChar * relate,
                     SpiceDouble      refval,
                     SpiceDouble      adjust,
                     SpiceDouble      step,
                     SpiceInt         nintvls,
                     SpiceCell      * cnfine,
                     SpiceCell      * result)

    cdef void gfsep_c(ConstSpiceChar * targ1,
                      ConstSpiceChar * shape1,
                      ConstSpiceChar * inframe1,
                      ConstSpiceChar * targ2,
                      ConstSpiceChar * shape2,
                      ConstSpiceChar * inframe2,
                      ConstSpiceChar * abcorr,
                      ConstSpiceChar * obsrvr,
                      ConstSpiceChar * relate,
                      SpiceDouble      refval,
                      SpiceDouble      adjust,
                      SpiceDouble      step,
                      SpiceInt         nintvls,
                      SpiceCell      * cnfine,
                      SpiceCell      * result)

    cdef void gfsntc_c(ConstSpiceChar      * target,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * method,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceChar      * dref,
                       ConstSpiceDouble[3]   dvec,
                       ConstSpiceChar      * crdsys,
                       ConstSpiceChar      * coord,
                       ConstSpiceChar      * relate,
                       SpiceDouble           refval,
                       SpiceDouble           adjust,
                       SpiceDouble           step,
                       SpiceInt              nintvls,
                       SpiceCell           * cnfine,
                       SpiceCell           * result)

    cdef void gfsubc_c(ConstSpiceChar * target,
                       ConstSpiceChar * fixref,
                       ConstSpiceChar * method,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       ConstSpiceChar * crdsys,
                       ConstSpiceChar * coord,
                       ConstSpiceChar * relate,
                       SpiceDouble      refval,
                       SpiceDouble      adjust,
                       SpiceDouble      step,
                       SpiceInt         nintvls,
                       SpiceCell      * cnfine,
                       SpiceCell      * result)

    cdef void gftfov_c(ConstSpiceChar * inst,
                       ConstSpiceChar * target,
                       ConstSpiceChar * tshape,
                       ConstSpiceChar * tframe,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       SpiceDouble      step,
                       SpiceCell      * cnfine,
                       SpiceCell      * result)

    cdef void gipool_c(ConstSpiceChar * name,
                       SpiceInt         start,
                       SpiceInt         room,
                       SpiceInt       * n,
                       SpiceInt       * ivals,
                       SpiceBoolean   * found)

    #H

    cdef SpiceDouble halfpi_c()

    #I

    cdef void illumf_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * target,
                       ConstSpiceChar      * ilusrc,
                       SpiceDouble           et,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceDouble[3]   spoint,
                       SpiceDouble         * trgepc,
                       SpiceDouble[3]        srfvec,
                       SpiceDouble         * phase,
                       SpiceDouble         * incdnc,
                       SpiceDouble         * emissn,
                       SpiceBoolean        * visibl,
                       SpiceBoolean        * lit)

    cdef void illumg_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * target,
                       ConstSpiceChar      * ilusrc,
                       SpiceDouble           et,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceDouble[3]   spoint,
                       SpiceDouble         * trgepc,
                       SpiceDouble[3]        srfvec,
                       SpiceDouble         * phase,
                       SpiceDouble         * incdnc,
                       SpiceDouble         * emissn)

    cdef void ilumin_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * target,
                       SpiceDouble           et,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceDouble[3]   spoint,
                       SpiceDouble         * trgepc,
                       SpiceDouble[3]        srfvec,
                       SpiceDouble         * phase,
                       SpiceDouble         * incdnc,
                       SpiceDouble         * emissn)


    #J

    cdef SpiceDouble j1900_c()

    cdef SpiceDouble j1950_c()

    cdef SpiceDouble j2000_c()

    cdef SpiceDouble j2100_c()

    cdef SpiceDouble jyear_c()

    #K

    #L

    cdef void latcyl_c(SpiceDouble    radius,
                       SpiceDouble    lon,
                       SpiceDouble    lat,
                       SpiceDouble *  r,
                       SpiceDouble *  clon,
                       SpiceDouble *  z )

    cdef void latrec_c(SpiceDouble    radius,
                       SpiceDouble    lon,
                       SpiceDouble    lat,
                       SpiceDouble[3] rectan)

    cdef void latsph_c(SpiceDouble    radius,
                       SpiceDouble    lon,
                       SpiceDouble    lat,
                       SpiceDouble *  rho,
                       SpiceDouble *  colat,
                       SpiceDouble *  slon)

    cdef void latsrf_c(ConstSpiceChar * method,
                       ConstSpiceChar * target,
                       SpiceDouble      et,
                       ConstSpiceChar * fixref,
                       SpiceInt         npts,
                       const void     * lonlat,
                       void           * srfpts)

    cdef void limbpt_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * target,
                       SpiceDouble           et,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * corloc,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceDouble[3]   refvec,
                       SpiceDouble           rolstp,
                       SpiceInt              ncuts,
                       SpiceDouble           schstp,
                       SpiceDouble           soltol,
                       SpiceInt              maxn,
                       SpiceInt            * npts,
                       void                * points,
                       SpiceDouble         * epochs,
                       void                * trmvcs)

    cdef SpiceDouble lspcn_c(ConstSpiceChar * body,
                             SpiceDouble      et,
                             ConstSpiceChar * abcorr)

    #M

    #N

    #O

    cdef void occult_c(ConstSpiceChar * targ1,
                       ConstSpiceChar * shape1,
                       ConstSpiceChar * frame1,
                       ConstSpiceChar * targ2,
                       ConstSpiceChar * shape2,
                       ConstSpiceChar * frame2,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       SpiceDouble      et,
                       SpiceInt       * ocltid)

    cdef void oscelt_c(ConstSpiceDouble[6] state,
                       SpiceDouble         et,
                       SpiceDouble         mu,
                       SpiceDouble[8]      elts)

    #P

    cdef void pckcov_c(ConstSpiceChar * pck,
                       SpiceInt         idcode,
                       SpiceCell      * cover)

    cdef void pckfrm_c(ConstSpiceChar * pck,
                       SpiceCell      * ids)

    cdef void pgrrec_c(ConstSpiceChar * body,
                       SpiceDouble      lon,
                       SpiceDouble      lat,
                       SpiceDouble      alt,
                       SpiceDouble      re,
                       SpiceDouble      f,
                       SpiceDouble[3]   rectan)

    cdef SpiceDouble phaseq_c(SpiceDouble       et,
                              ConstSpiceChar  * target,
                              ConstSpiceChar  * illmn,
                              ConstSpiceChar  * obsrvr,
                              ConstSpiceChar  * abcorr)

    cdef SpiceDouble pi_c()

    cdef void pxform_c(ConstSpiceChar *  fromstring,
                       ConstSpiceChar *  tostring,
                       SpiceDouble       et,
                       SpiceDouble[3][3] xform)

    cdef void pxfrm2_c(ConstSpiceChar *  frame_from,
                       ConstSpiceChar *  frame_to,
                       SpiceDouble       etfrom,
                       SpiceDouble       etto,
                       SpiceDouble[3][3] rotate)

    #Q
    cdef void qcktrc_c(SpiceInt    tracelen,
                       SpiceChar * trace)

    #R
    cdef void radrec_c(SpiceDouble range,
                       SpiceDouble ra,
                       SpiceDouble dec,
                       SpiceDouble[3] rectan)

    cdef void recazl_c(ConstSpiceDouble[3] rectan,
                       SpiceBoolean        azccw,
                       SpiceBoolean        elplsz,
                       SpiceDouble       * range,
                       SpiceDouble       * az,
                       SpiceDouble       * el)

    cdef void reccyl_c(ConstSpiceDouble[3]  rectan,
                       SpiceDouble        * r,
                       SpiceDouble        * clon,
                       SpiceDouble        * z)

    cdef void recgeo_c(ConstSpiceDouble[3]  rectan,
                       SpiceDouble          re,
                       SpiceDouble          f,
                       SpiceDouble        * lon,
                       SpiceDouble        * lat,
                       SpiceDouble        * alt)

    cdef void reclat_c(ConstSpiceDouble[3] rectan,
                       SpiceDouble       * radius,
                       SpiceDouble       * lon,
                       SpiceDouble       * lat)

    cdef void recpgr_c(ConstSpiceChar   * body,
                       SpiceDouble[3]     rectan,
                       SpiceDouble        re,
                       SpiceDouble        f,
                       SpiceDouble      * lon,
                       SpiceDouble      * lat,
                       SpiceDouble      * alt)

    cdef void recrad_c(ConstSpiceDouble[3] rectan,
                       SpiceDouble       * range,
                       SpiceDouble       * ra,
                       SpiceDouble       * dec)

    cdef void recsph_c(ConstSpiceDouble[3]  rectan,
                       SpiceDouble        * r,
                       SpiceDouble        * colat,
                       SpiceDouble        * slon)

    cdef void reset_c()

    cdef SpiceDouble rpd_c()

    #S

    cdef void scdecd_c(SpiceInt        sc,
                       SpiceDouble     sclkdp,
                       SpiceInt        scllen,
                       SpiceChar     * sclkch)

    cdef void scencd_c(SpiceInt         sc,
                        ConstSpiceChar * sclkch,
                        SpiceDouble    * sclkdp)

    cdef void sce2c_c(SpiceInt        sc,
                      SpiceDouble     et,
                      SpiceDouble   * sclkdp)

    cdef void sce2s_c(SpiceInt        sc,
                      SpiceDouble     et,
                      SpiceInt        scllen,
                      SpiceChar     * sclkch)

    cdef void scs2e_c(SpiceInt          sc,
                      ConstSpiceChar  * sclkch,
                      SpiceDouble     * et)

    cdef void sct2e_c(SpiceInt       sc,
                      SpiceDouble    sclkdp,
                      SpiceDouble  * et)

    cdef SpiceDouble spd_c()

    cdef void sphcyl_c(SpiceDouble   radius,
                       SpiceDouble   colat,
                       SpiceDouble   slon,
                       SpiceDouble * r,
                       SpiceDouble * clon,
                       SpiceDouble * z)

    cdef void sphlat_c(SpiceDouble   r,
                       SpiceDouble   colat,
                       SpiceDouble   slon,
                       SpiceDouble * radius,
                       SpiceDouble * lon,
                       SpiceDouble * lat)

    cdef void sphrec_c(SpiceDouble    r,
                       SpiceDouble    colat,
                       SpiceDouble    slon,
                       SpiceDouble[3] rectan)

    cdef void spkez_c(SpiceInt         target,
                      SpiceDouble      epoch,
                      ConstSpiceChar * frame,
                      ConstSpiceChar * abcorr,
                      SpiceInt         observer,
                      SpiceDouble[6]   state,
                      SpiceDouble    * lt)

    cdef void spkezp_c(SpiceInt         targ,
                       SpiceDouble      et,
                       ConstSpiceChar * ref,
                       ConstSpiceChar * abcorr,
                       SpiceInt         obs,
                       SpiceDouble[3]   ptarg,
                       SpiceDouble    * lt)

    cdef void spkezr_c(ConstSpiceChar * target,
                       SpiceDouble      epoch,
                       ConstSpiceChar * frame,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * observer,
                       SpiceDouble[6]   state,
                       SpiceDouble    * lt)

    cdef void spkpos_c(ConstSpiceChar * targ,
                       SpiceDouble      et,
                       ConstSpiceChar * ref,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obs,
                       SpiceDouble[3]   ptarg,
                       SpiceDouble * lt)

    cdef void spkapo_c(SpiceInt               targ,
                       SpiceDouble            et,
                       ConstSpiceChar       * ref,
                       ConstSpiceDouble[6]    sobs,
                       ConstSpiceChar       * abcorr,
                       SpiceDouble[3]         ptarg,
                       SpiceDouble          * lt)

    cdef void spkpvn_c(SpiceInt             handle,
                       ConstSpiceDouble[5]  descr,
                       SpiceDouble          et,
                       SpiceInt           * ref,
                       SpiceDouble[6]       state,
                       SpiceInt           * center)

    cdef void spkssb_c(SpiceInt           targ,
                       SpiceDouble        et,
                       ConstSpiceChar   * ref,
                       SpiceDouble[6]     starg)

    cdef void spkgeo_c(SpiceInt          targ,
                       SpiceDouble       et,
                       ConstSpiceChar  * ref,
                       SpiceInt          obs,
                       SpiceDouble[6]    state,
                       SpiceDouble     * lt)

    cdef void spkgps_c(SpiceInt           targ,
                       SpiceDouble        et,
                       ConstSpiceChar   * ref,
                       SpiceInt           obs,
                       SpiceDouble[3]     pos,
                       SpiceDouble      * lt)

    cdef void spkcpo_c(ConstSpiceChar       * target,
                       SpiceDouble            et,
                       ConstSpiceChar       * outref,
                       ConstSpiceChar       * refloc,
                       ConstSpiceChar       * abcorr,
                       ConstSpiceDouble[3]    obspos,
                       ConstSpiceChar       * obsctr,
                       ConstSpiceChar       * obsref,
                       SpiceDouble[6]         state,
                       SpiceDouble          * lt)

    cdef void spkcpt_c(ConstSpiceDouble[3]    trgpos,
                       ConstSpiceChar       * trgctr,
                       ConstSpiceChar       * trgref,
                       SpiceDouble            et,
                       ConstSpiceChar       * outref,
                       ConstSpiceChar       * refloc,
                       ConstSpiceChar       * abcorr,
                       ConstSpiceChar       * obsrvr,
                       SpiceDouble[6]         state,
                       SpiceDouble          * lt)

    cdef void spkcvo_c(ConstSpiceChar       * target,
                       SpiceDouble            et,
                       ConstSpiceChar       * outref,
                       ConstSpiceChar       * refloc,
                       ConstSpiceChar       * abcorr,
                       ConstSpiceDouble[6]    obssta,
                       SpiceDouble            obsepc,
                       ConstSpiceChar       * obsctr,
                       ConstSpiceChar       * obsref,
                       SpiceDouble[6]         state,
                       SpiceDouble          * lt)

    cdef void spkcvt_c(ConstSpiceDouble[6]   trgsta,
                       SpiceDouble           trgepc,
                       ConstSpiceChar      * trgctr,
                       ConstSpiceChar      * trgref,
                       SpiceDouble           et,
                       ConstSpiceChar      * outref,
                       ConstSpiceChar      * refloc,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       SpiceDouble[6]        state,
                       SpiceDouble         * lt)

    cdef void spkcov_c(ConstSpiceChar * spk,
                       SpiceInt         idcode,
                       SpiceCell      * cover)

    cdef void spkobj_c(ConstSpiceChar * spk,
                       SpiceCell      * ids)

    cdef void sincpt_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * target,
                       SpiceDouble           et,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceChar      * dref,
                       ConstSpiceDouble[3]   dvec,
                       SpiceDouble[3]        spoint,
                       SpiceDouble         * trgepc,
                       SpiceDouble[3]        srfvec,
                       SpiceBoolean        * found)

    cdef void srfrec_c(SpiceInt      body,
                       SpiceDouble   lon,
                       SpiceDouble   lat,
                       SpiceDouble[3]   rectan)

    cdef void srfc2s_c(SpiceInt        code,
                       SpiceInt        bodyid,
                       SpiceInt        srflen,
                       SpiceChar     * srfstr,
                       SpiceBoolean  * isname)

    cdef void srfcss_c(SpiceInt         code,
                       ConstSpiceChar * bodstr,
                       SpiceInt         srflen,
                       SpiceChar      * srfstr,
                       SpiceBoolean   * isname)

    cdef void srfnrm_c(ConstSpiceChar * method,
                       ConstSpiceChar * target,
                       SpiceDouble      et,
                       ConstSpiceChar * fixref,
                       SpiceInt         npts,
                       const void     * srfpts,
                       void           * normls)

    cdef void srfs2c_c(ConstSpiceChar * srfstr,
                       ConstSpiceChar * bodstr,
                       SpiceInt       * code,
                       SpiceBoolean   * found)

    cdef void srfscc_c(ConstSpiceChar * surfce,
                       SpiceInt         bodyid,
                       SpiceInt       * surfid,
                       SpiceBoolean   * found)

    cdef void subpnt_c(ConstSpiceChar * method,
                       ConstSpiceChar * target,
                       SpiceDouble      et,
                       ConstSpiceChar * fixref,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       SpiceDouble[3]   spoint,
                       SpiceDouble    * trgepc,
                       SpiceDouble[3]   srfvec)

    cdef void subslr_c(ConstSpiceChar * method,
                       ConstSpiceChar * target,
                       SpiceDouble      et,
                       ConstSpiceChar * fixref,
                       ConstSpiceChar * abcorr,
                       ConstSpiceChar * obsrvr,
                       SpiceDouble[3]   spoint,
                       SpiceDouble    * trgepc,
                       SpiceDouble[3]   srfvec)

    cdef void str2et_c(ConstSpiceChar * date,
                       SpiceDouble * et)

    cdef void sxform_c(ConstSpiceChar *  fromstring,
                       ConstSpiceChar *  tostring,
                       SpiceDouble       et,
                       SpiceDouble[6][6] xform)
    # T

    cdef void tangpt_c(ConstSpiceChar    * method,
                       ConstSpiceChar    * target,
                       SpiceDouble         et,
                       ConstSpiceChar    * fixref,
                       ConstSpiceChar    * abcorr,
                       ConstSpiceChar    * corloc,
                       ConstSpiceChar    * obsrvr,
                       ConstSpiceChar    * dref,
                       ConstSpiceDouble[3] dvec,
                       SpiceDouble[3]      tanpt,
                       SpiceDouble       * alt,
                       SpiceDouble       * range,
                       SpiceDouble[3]      srfpt,
                       SpiceDouble       * trgepc,
                       SpiceDouble[3]      srfvec)


    cdef void termpt_c(ConstSpiceChar      * method,
                       ConstSpiceChar      * ilusrc,
                       ConstSpiceChar      * target,
                       SpiceDouble           et,
                       ConstSpiceChar      * fixref,
                       ConstSpiceChar      * abcorr,
                       ConstSpiceChar      * corloc,
                       ConstSpiceChar      * obsrvr,
                       ConstSpiceDouble[3]   refvec,
                       SpiceDouble           rolstp,
                       SpiceInt              ncuts,
                       SpiceDouble           schstp,
                       SpiceDouble           soltol,
                       SpiceInt              maxn,
                       SpiceInt            * npts,
                       void                * points,
                       SpiceDouble         * epochs,
                       void                * trmvcs)


    cdef void timout_c(SpiceDouble        et,
                       ConstSpiceChar   * pictur,
                       SpiceInt           outlen,
                       ConstSpiceChar   * output)


    cdef SpiceDouble trgsep_c(SpiceDouble      et,
                              ConstSpiceChar * targ1,
                              ConstSpiceChar * shape1,
                              ConstSpiceChar * frame1,
                              ConstSpiceChar * targ2,
                              ConstSpiceChar * shape2,
                              ConstSpiceChar * frame2,
                              ConstSpiceChar * obsrvr,
                              ConstSpiceChar * abcorr)

    cdef SpiceDouble twopi_c()


    cdef SpiceDouble tyear_c()

    # U

    cdef SpiceDouble unitim_c(SpiceDouble      epoch,
                              ConstSpiceChar * insys,
                              ConstSpiceChar * outsys)

    cdef void unload_c(ConstSpiceChar * file)

    cdef void utc2et_c(ConstSpiceChar * utcstr, 
                       SpiceDouble * et)

    # X 

    cdef void xfmsta_c(ConstSpiceDouble[6]  istate,
                       ConstSpiceChar     * icosys,
                       ConstSpiceChar     * ocosys,
                       ConstSpiceChar     * body,
                       SpiceDouble[6]       ostate)