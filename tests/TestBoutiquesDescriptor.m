classdef TestBoutiquesDescriptor < BaseTest
    %TESTBOUTIQUESDESCRIPTOR Validate the Boutiques descriptor of the container CLI (containers/quidbbids.json)
    % NB: jsondecode mangles hyphenated JSON keys into valid MATLAB identifiers (e.g. "command-line"
    % becomes command_line), so the checks below use the mangled names

    methods(Test)

        function testDescriptorValid(testCase)
            rootdir  = fileparts(fileparts(mfilename('fullpath')));
            descfile = fullfile(rootdir, 'containers', 'quidbbids.json');
            testCase.verifyTrue(isfile(descfile), 'containers/quidbbids.json must exist');
            desc = jsondecode(fileread(descfile));

            % Required Boutiques descriptor fields (mangled names)
            for f = ["name", "command_line", "inputs", "output_files", "schema_version", "tool_version", "custom"]
                testCase.verifyTrue(isfield(desc, char(f)), sprintf('descriptor is missing required field: %s', f));
            end
            testCase.verifyEqual(string(desc.schema_version), "0.5", 'schema-version must be "0.5"');

            % Both container flavors are referenced (docker in container-image, apptainer in custom)
            testCase.verifyTrue(isfield(desc, 'container_image') && string(desc.container_image.type) == "docker", ...
                'container-image must reference the docker image');
            testCase.verifyTrue(isfield(desc.custom, 'apptainer_image') && contains(string(desc.custom.apptainer_image), "oras://"), ...
                'custom.apptainer-image must reference the apptainer/sif image (oras://ghcr.io/...)');

            % tool-version stays in sync with the toolbox version
            testCase.verifyEqual(string(desc.tool_version), string(qb.version()), ...
                'descriptor tool-version must match qb.version() (project.json)');

            % Inputs: unique ids, required properties, value-keys used in command-line
            % NB: jsondecode returns a cell array of structs for heterogeneous object arrays
            ids = string(cellfun(@(x) string(x.id), desc.inputs));
            testCase.verifyEqual(numel(ids), numel(unique(ids)), 'input ids must be unique');
            for k = 1:numel(desc.inputs)
                inp = desc.inputs{k};
                for f = ["id", "name", "type", "value_key"]
                    testCase.verifyTrue(isfield(inp, char(f)), sprintf('input #%d is missing: %s', k, f));
                end
                testCase.verifyTrue(contains(desc.command_line, inp.value_key), ...
                    sprintf('command-line does not contain the value-key of input "%s"', inp.id));
            end

            % Every command-line flag in the descriptor must exist in the compiled-app CLI
            mcr = fileread(fullfile(rootdir, 'containers', 'quidbbids_mcr.m'));
            for k = 1:numel(desc.inputs)
                if isfield(desc.inputs{k}, 'command_line_flag')
                    flag = string(desc.inputs{k}.command_line_flag);
                    key = erase(flag, "--");
                    testCase.verifyTrue(contains(mcr, '"' + key + '"') || contains(mcr, "'" + key + "'"), ...
                        sprintf('CLI flag %s of the descriptor is not handled in quidbbids_mcr.m', flag));
                end
            end
        end

    end
end
