function mantest_dccn(datasets)

arguments
    datasets string = ["ABRIM_MEGRE", "MCR-MWI_VFA", "Hamburg_MPM"]
end

% MANTEST_DCCN is a manual test script that performs integration test runs on various DCCN datasets

% Clear QuIDBBIDS classes from cache to ensure that the latest code is used
qbfiles = [dir(fullfile(fileparts(fileparts(mfilename('fullpath'))), '+qb', '**', '*.m'));
           dir(fullfile(fileparts(mfilename('fullpath')), '*.m'))];
for f = 1:length(qbfiles)
    clear(qbfiles(f).name(1:end-2))
end

if isunix
    restoredefaultpath
    addpath('/home/common/matlab/sepia/sepia_1.3.0.0')
    sepia_addpath
    testdata = '/project/3032002.02/testdata';
else
    testdata = 'P:\3032002.02\testdata';
end
addpath(fileparts(fileparts(mfilename('fullpath'))))
qb.resetconfig;             % Useful when running the development version

%% ABRIM_MEGRE
if ismember("ABRIM_MEGRE", datasets)
    quidb = qb.QuIDBBIDS(fullfile(testdata, 'bids_ABRIM_MEGRE'), "", "", "default")
    quidb.deliverables = ["Chimap", "R2starmap", "MP2RAGE_T1w"];
    quidb.config.QSMWorker.unwrap.isEddyCorrect.value = 1;
    quidb.config.MEGREprepWorker.denoising.method.value = "MPPCA";
    quidb.config.MP2RAGEWorker.NumberShots.value = 176;
    quidb.config.General.useHPC.value = true;
    quidb.config.General.tag.value = "manualtest";
    mgr = quidb.get_manager();
    mgr.start_workflow()

    % Make QC reports
    if isunix
        fprintf('Generating QC reports for the ABRIM_MEGRE dataset -> %s', quidb.outputdir)
        system(sprintf(['(module load bidscoin; cd %s;' ...
            'slicereport %s anat/*T1w*       -r report_T1w;' ...
            'slicereport %s anat/*R2starmap* -r report_R2starmap --options i 5 50;' ...
            'slicereport %s anat/*Chimap*    -r report_Chimap    --options i -0.15 0.3) < /dev/null > /dev/null 2>&1'], ...
            fileparts(quidb.outputdir), repmat(quidb.outputdir,1,3)));
        fprintf(' Done\n')
    end
end

%% MCR-MWI_VFA
if ismember("MCR-MWI_VFA", datasets)
    quidb = qb.QuIDBBIDS(fullfile(testdata, 'bids_MCR-MWI_VFA'), "", "", "default")
    quidb.resumes.R1R2starWorker.preferred = true;     % Optional, else GUI usage
    quidb.resumes.MCR_GPUWorker.preferred = true;   % Optional, else GUI usage
    quidb.config.VFAprepWorker.denoising.method.value = "tMPPCA";
    quidb.config.General.useHPC.value = true;

    % First run the non-GPU part of the workflow
    quidb.config.General.HPC.value = {'memreq',20e9, 'timreq',48*36e2};
    quidb.config.General.tag.value = "MRtrix3";
    quidb.deliverables = "MWFmap_ortho";
    quidb.get_manager()
    quidb.manager.start_workflow()

    % Then run the GPU part of the workflow, but now with the NODDI model
    quidb.config.General.HPC.value = {'memreq',20e9, 'timreq',10*36e2, 'options','--partition=gpu --gres=gpu:1 --constraint=nomig'};    % MIG/NOMIG -> Crashes with NVML errors on partitioned GPUs
    quidb.config.General.tag.value = "NODDI";
    quidb.config.DWIprepWorker.Model.value = "NODDI";  % Use the NODDI model to derive the diffusion priors for DI-MWI
    quidb.deliverables = ["R1map_SCR", "R2starmap_SCR", "Chimap", "MWFmap"];
    quidb.get_manager()
    quidb.manager.force = "DWIprepWorker";
    quidb.manager.start_workflow()

    % Expected warnings (due to missing data):
    % ⛔ QuIDBBIDS warnings found for sub-003_ses-mri01:
    % | [22-Oct-2026 22:48:03] More than one T1w "withinGRE" reference image found, using: /project/3032002.02/testdata/bids_MCR-MWI_VFA/derivatives/QuIDBBIDS_work/sub-003/ses-mri01/anat/sub-003_ses-mri01_echo-1_flip-3_space-withinGRE_desc-synthetic_T1w.nii.gz
    % ⛔ QuIDBBIDS errors found for sub-002_ses-mri01:
    % | [22-Oct-2026 22:54:41] DWIprepWorker could not produce the requested DWItheta item (sub-002/ses-mri01)
    % | [22-Oct-2026 22:54:42] DWIprepWorker could not produce the requested DWIicvf item (sub-002/ses-mri01)
    % | [22-Oct-2026 22:54:44] DWIprepWorker could not produce the requested DWIff item (sub-002/ses-mri01)
    % ⛔ QuIDBBIDS errors found for sub-002_ses-mri02:
    % | [22-Oct-2026 22:54:40] DWIprepWorker could not produce the requested DWItheta item (sub-002/ses-mri02)
    % | [22-Oct-2026 22:54:41] DWIprepWorker could not produce the requested DWIicvf item (sub-002/ses-mri02)
    % | [22-Oct-2026 22:54:43] DWIprepWorker could not produce the requested DWIff item (sub-002/ses-mri02)
    % ⛔ QuIDBBIDS errors found for sub-003_ses-mri02:
    % | [22-Oct-2026 22:52:51] DWIprepWorker could not produce the requested DWItheta item (sub-003/ses-mri02)
    % | [22-Oct-2026 22:52:53] DWIprepWorker could not produce the requested DWIicvf item (sub-003/ses-mri02)
    % | [22-Oct-2026 22:52:55] DWIprepWorker could not produce the requested DWIff item (sub-003/ses-mri02)    
    % Warning: MATLAB:nearlySingularMatrix: Matrix is close to singular or badly scaled. Results may be inaccurate. RCOND =  6.625125e-17. 

    % Make QC reports
    if isunix
        fprintf('Generating QC reports for the MCR-MWI_VFA dataset -> %s', quidb.outputdir)
        system(sprintf(['(module load bidscoin; cd %s;' ...
            'slicereport %s anat/*R1R2s*R1map*     -r report_R1map_gacelle     --options i 0.2 1.5;' ...
            'slicereport %s anat/*R1R2s*R2starmap* -r report_R2starmap_gacelle --options i 5 50;' ...
            'slicereport %s anat/*MWFmap*          -r report_MWFmap            --options i 0 0.2;' ...
            'slicereport %s anat/*Chimap*          -r report_Chimap            --options i -0.15 0.3) < /dev/null > /dev/null 2>&1'], ...
            fileparts(quidb.outputdir), repmat(quidb.outputdir,1,4)));
        fprintf(' Done\n')
    end
end

%% Hamburg_MPM
if ismember("Hamburg_MPM", datasets)
    quidb = qb.QuIDBBIDS(fullfile(testdata, 'bids_Hamburg_MPM'), "", "", "default")
    quidb.resumes.R1R2starWorker.preferred = true;     % Optional, else GUI usage
    quidb.resumes.MCR_GPUWorker.preferred = true;   % Optional, else GUI usage
    quidb.config.General.useHPC.value = true;
    quidb.config.B1prepWorker.FAscaling.value = 100;
    quidb.config.QSMWorker.unwrap.isEddyCorrect.value = 1;

    % First run the non-GPU part of the workflow
    % quidb.deliverables = [quidb.resumes.R1R2starWorker.needs, quidb.resumes.MCR_GPUWorker.needs];  % Alternatively: p=[]; for fn = fieldnames(quidb.resumes)', if quidb.resumes.(char(fn)).usesGPU, p = [p, quidb.resumes.(char(fn)).needs]; end, end, quidb.deliverables = p;
    % quidb.get_manager()
    % quidb.manager.start_workflow()

    % Then run the GPU part of the workflow
    quidb.config.General.HPC.value = {'memreq',100e9, 'timreq',10*36e2, 'options','--partition=gpu40g --gres=gpu:1 --constraint=nomig'};    % MIG/NOMIG -> Crashes with NVML errors on partitioned GPUs
    quidb.deliverables = ["R1map_SCR", "R2starmap_SCR", "Chimap", "MWFmap"];
    quidb.get_manager()
    quidb.manager.start_workflow()

    % Expected warnings (due to missing data):
    % ⛔ QuIDBBIDS warnings found for sub-phy001_ses-001:
    % | [26-Nov-2026 13:31:30] One or more of the QSIPrep/QSIRecon directories are missing. Cannot generate DWI workitems for DI-MWI analysis.
    % | [26-Nov-2026 13:31:31] One or more of the QSIPrep/QSIRecon directories are missing. Cannot generate DWI workitems for DI-MWI analysis.
    % etc.

    % Make QC reports
    if isunix
        fprintf('Generating QC reports for the Hamburg_MPM dataset -> %s', quidb.outputdir);
        system(sprintf(['(module load bidscoin; cd %s;' ...
            'slicereport %s anat/*R1R2s*R1map*     -r report_R1map_gacelle     --options i 0.2 1.5;' ...
            'slicereport %s anat/*R1R2s*R2starmap* -r report_R2starmap_gacelle --options i 5 50;' ...
            'slicereport %s anat/*MWFmap*          -r report_MWFmap            --options i 0 0.2;' ...
            'slicereport %s anat/*Chimap*          -r report_Chimap            --options i -0.15 0.3) < /dev/null > /dev/null 2>&1'], ...
            fileparts(quidb.outputdir), repmat(quidb.outputdir,1,4)));
        fprintf(' Done\n')
    end
end
