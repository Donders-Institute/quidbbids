================================
Container image license manifest
================================

The QuIDBBIDS container image is an aggregate: each bundled component keeps its own license.
This manifest lists every component of the image built from ``containers/Dockerfile`` (and
``containers/apptainer.def``) together with its license, so that redistributors and end-users
know their obligations.

All entries below were verified against the upstream projects on 2026-11-30. The repo source
itself (without ``containers/sepia/external/``) is and stays GPL-3.0-or-later.

QuIDBBIDS and bundled source components
=======================================

=================================  ============================  ==============================================
Component                          License                       Origin
=================================  ============================  ==============================================
QuIDBBIDS (+qb, containers, docs)  GPL-3.0-or-later              https://github.com/Donders-Institute/quidbbids
EPG-X                              MIT                           git submodule (dependencies/EPG-X)
FANSI_toolbox                      open-source; no license file  git submodule (dependencies/FANSI_toolbox)
MEDI_toolbox                       open-source; no license file  git submodule (dependencies/MEDI_toolbox)
MP-PCA-Denoising                   GPL-2.0-or-later              git submodule (dependencies/MP-PCA-Denoising)
Tensor-MP-PCA                      GPL-3.0                       git submodule (dependencies/Tensor-MP-PCA)
bids-matlab                        MIT                           git submodule (dependencies/bids-matlab)
despot1                            open-source; no license file  git submodule (dependencies/despot1)
gacelle                            GPL-3.0                       git submodule (dependencies/gacelle)
mwi                                open-source; no license file  git submodule (dependencies/mwi)
qsub                               GPL-3.0                       git submodule (dependencies/qsub)
sepia                              MIT                           git submodule (dependencies/sepia)
spm                                GPL-2.0 (exception clause)    git submodule (dependencies/spm)
vTR-qMRI                           GPL-3.0                       git submodule (dependencies/vTR-qMRI)
=================================  ============================  ==============================================

Note (per ``docs/installation.rst``): every submodule is a separate open-source project (MIT
or GPL) compatible with the GPL-3.0-or-later license of QuIDBBIDS; a few carry no explicit
license file, in which case the upstream project's terms apply (see the ``LICENSE`` or
``COPYING`` file in each ``dependencies/<name>`` folder).

SEPIA external toolboxes (end-user provided)
============================================

``containers/sepia/external/`` is **not** distributed with the QuIDBBIDS repository (git-
ignored). Before building the image, the builder must place the SEPIA external toolboxes
there themselves:

=========  =======================================  =============================================
Component  License                                  Notes
=========  =======================================  =============================================
SEGUE      Commercial (UCLB xip product)            Builder/end-user must obtain a license; gates
                                                    phase unwrapping
MRISC      Commercial (UCLB xip product)            Builder/end-user must obtain a license; gates
                                                    TKD/iterTik/dirTik inversion
STISuite   No explicit license file; upstream       Gates phase unwrapping, background field
           disclaimer: academic research use only,  removal, dipole inversion
           no commercial or clinical use permitted
=========  =======================================  =============================================

Note: **whoever builds and publishes the image is responsible for holding the required
licenses for these components**; the QuIDBBIDS repository and its maintainers do not
distribute them. Public image builds should omit them (community variant) unless
redistribution under their terms is confirmed. In particular, the STI Suite upstream
disclaimer permits academic research use only, so publicly redistributed images must omit
it (as they must omit the commercial SEGUE/MRISC toolboxes).

Base image and system components
================================

===========================  ======================================  ============================================
Component                    License                                 Notes
===========================  ======================================  ============================================
MATLAB base image            MathWorks image license terms           mathworks/matlab-deep-learning (or
                                                                     mathworks/matlab); running the compiled app
                                                                     needs no MATLAB license (runtime)
MATLAB Compiler output       Redistribution per MathWorks MCR terms  mcc-compiled standalone app; the MATLAB
                                                                     installation acts as runtime root
MRITOOLS bundle              MIT (CompileMRI.jl by korbinian90)      Prebuilt binaries (ROMEO, CLEAR-SWI,
                                                                     MCPC-3D-S) downloaded during the image
                                                                     build into sepia/external/MRITOOLS;
MRtrix3                      MPL-2.0                                 apt-get install mrtrix3 (Debian package;
                                                                     DWIprepWorker)
SynthStrip (mri_synthstrip)  FreeSurfer Software License Agreement   copied from freesurfer/synthstrip image;
                             v1.0 (custom: free with registration,   brain extraction shipped with FreeSurfer
                             redistribution restricted)              
HD-BET                       Apache-2.0                              pip-installed (MIC-DKFZ/HD-BET)
PyTorch (HD-BET backend)     BSD-3-Clause-style (custom license      pip-installed CPU build
                             incl. patent grant)                     (download.pytorch.org/whl/cpu)
NIfTI tools (in SEPIA)       BSD-2-Clause (Jimmy Shen, 2014)         sepia/utils/nifti/NIfTI_20140122/license.txt
===========================  ======================================  ============================================

Maintenance
===========

Keep this manifest in sync with ``containers/Dockerfile`` and ``containers/apptainer.def``
whenever a dependency is added, removed or bumped.
