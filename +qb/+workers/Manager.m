classdef Manager < handle
%MANAGER Manages the entire workflow to make the deliverables that the user wants
%
% This class defines the common interface and base functionality for creating a team of workers from
% the pool, and putting the team to work.
%
% Workflow:
%   0. User initializes the coordinator, sets config parameters and deliverables, and creates the Manager
%   1. Manager loads an existing workflow from the output directory (if present) and asks user
%      what workitems to force, i.e. recompute if already present instead of reusing them.
%   2. Manager assembles a team that can make the deliverables (and asks the user for help if needed)
%   3. Manager saves the workflow settings in the derivative output folder
%   4. Manager puts the team to work (subject by subject or in parallel):
%       a. For each deliverable, the manager asks the responsible team worker to produce it
%       b. If this worker needs a workitem to get the work done, he/she will ask another
%          team worker to produce it. In turn, that worker can ask other team workers to
%          produce their workitems -- all the way up until only raw BIDS data items are needed
%   5. Manager monitors the progress of the workers and informs the user until all work is done
%   6. Manager fetches the deliverables and copies them to the output directory
%
% Limitation:
%   In the workflow, each workitem is always made by the same worker, i.e. it is not possible to
%   have a certain workitem produced by one worker in one part of the workflow, but in another part
%   have that same workitem produced by another worker. The alternative would be to specify the
%   complete workflow (i.e. all nodes in the graph), which is a much more complicated thing to do
%
% See also: qb.QuIDBBIDS (for overview)


properties
    team = struct.empty()   % The resumes of the workers that will produce the deliverables: team.(workitem) -> worker resume
    workflow = digraph()    % The workflow graph as a MATLAB digraph object
    coord                   % The coordinator that help the manager with administrative tasks
    force = strings(1,0)    % List of workers for which the work should be forced, even if the subject is locked or existing results exist
    interactive = true      % If true, the manager will ask the user for help when needed (false = useful for automated testing)
end


methods

    function obj = Manager(coord)
        % Constructor for the Manager class

        arguments
            coord     qb.workers.Coordinator    % The coordinator that help the manager with administrative tasks
        end

        % Set and load existing workflow data into OBJ
        obj.coord = coord;
        obj.load_properties()

        % Create the team and workflow
        if isempty(fieldnames(obj.team)) || ~all(isfield(obj.team, obj.coord.deliverables))
            obj.update_team(true)
        else
            obj.draw_workflow(true);
        end
    end

    function set.force(obj, val)
        % Check if the force property is stored as a valid string row
        if ~ismember(class(val), {'string', 'char'})
            error('QuIDBBIDS:Manager:InvalidForce', 'The force property must be a string or char array')
        end
        workers = intersect(fieldnames(obj.coord.resumes), obj.workflow.Nodes.Name);   %#ok<MCSUP>
        if isempty(val) || all(strlength(val) == 0)
            obj.force = strings(1,0);
        elseif all(ismember(string(val), workers))
            obj.force = unique(string(val(:)'));
        else
            error('QuIDBBIDS:Manager:InvalidForce', 'The force property must be a subset of the available workers:%s', sprintf(' "%s"', workers{:}))
        end
        obj.draw_workflow();
    end

    function create_team(obj, workitems, recurse_)
        %CREATE_TEAM Selects workers from the pool that together are capable of making the WORKITEMS (deliverables).
        %
        % Asks the user for help if needed. The assembled team is stored in the TEAM property, which is a struct
        % with fields corresponding to the workitems and value corresponding to the resume of the worker that will
        % produce the workitem.
        %
        % CREATE_TEAM also sets and saves the obj.workflow graph
        %
        % NB: RECURSE_ is a private argument that should not be used

        arguments
            obj
            workitems {mustBeText} = obj.coord.deliverables
            recurse_ logical       = false
        end

        % Reset the team
        if ~recurse_
            obj.team = struct();
        end

        if isempty(workitems)
            return
        end

        % Find and select one capable worker per workitem
        for workitem = string(workitems(:)')                % The workitem with optional regexp pattern

            % Filter out the raw/deriv workitems (as they are not made by QuIDBBIDS)
            if startsWith(workitem, ["raw_", "deriv_"])
                continue
            end

            % First put all capable workers in the team
            for name = fieldnames(obj.coord.resumes)'       % Iterate over all available workers
                worker = obj.coord.resumes.(char(name));
                makes  = worker.makes();
                items  = ~cellfun(@isempty, regexp(cellstr(makes), "^" + workitem + "$"));

                % Add to the team if the worker is capable
                for workitem_ = makes(items)                % Loop over the actual matching workitems (without optional regexp pattern)
                    if isfield(obj.team, workitem_)         % Append the worker to the list
                        if ~ismember(worker.name, [obj.team.(workitem_).name])    % Check if we haven't already added this worker
                            obj.team.(workitem_)(end+1) = worker;
                        end
                    else                                    % Or create a new list
                        obj.team.(workitem_) = worker;
                    end
                end
            end
            if all(cellfun(@isempty, regexp(fieldnames(obj.team), "^" + workitem + "$")))
                error('QuIDBBIDS:WorkItem:NoWorker', 'Could not find a worker + input data for making: %s', workitem)
            end

            % Then select one worker per workitem and recursively add the workers needed to make the workitem
            for item = fieldnames(obj.team)'                % NB: workitem_ is without regexp pattern
                if regexp(char(item), workitem)
                    workitem_ = char(item);
                    obj.selectworker(workitem_)             % Keep the preferred worker only (if multiple)
                    if length(obj.team.(workitem_)) > 1     % User cancelled the selection
                        obj.team = struct();                % Reset the team to avoid inconsistent state
                        return
                    end
                    obj.create_team(obj.team.(workitem_).needs, true)   % Recursively add upstream workers to the team
                end
            end

        end

        % Plot and save the team workflow graph
        if ~recurse_
            obj.draw_workflow_()    % Draw the workflow graph (also sets obj.workflow)
            H = findall(groot, Tag='workflow_graph');
            if isvalid(H)
                exportgraphics(H.Parent, regexprep(obj.coord.workflowfile, "(.*)\.mat$", "$1.png"))
            end
        end

    end

    function update_team(obj, newaxes)
        %UPDATE_TEAM Rebuilds the team of workers for the current deliverables and redraws the workflow graph
        %
        % UPDATE_TEAM() calls CREATE_TEAM to reassemble obj.team from obj.coord.deliverables (discarding any stale
        % workers) and then redraws the workflow graph. Use this whenever the deliverables have changed.
        % NB: rebuilding resets the preferred worker selections.
        %
        % Inputs:
        %   NEWAXES - A boolean indicating whether to redraw the workflow graph on a new axes. Default = false

        arguments
            obj
            newaxes logical = false
        end

        % Announce the rebuild when a previously assembled (or loaded) team is being replaced
        if ~isempty(fieldnames(obj.team))
            disp("🔄 Manager updates the team")
        end

        obj.create_team()
        obj.draw_workflow(newaxes)
    end

    function members = team_members(obj)
        %TEAM_MEMBERS Returns the names of the workers in the team

        members = string.empty();
        for workitem = string(fieldnames(obj.team))'
            members(end+1) = string(obj.team.(workitem).name);  %#ok<AGROW>
        end
        if ~isempty(members)
            members = unique(members);
        end
    end

    function load_properties(obj)
        %LOAD_PROPERTIES Loads all manager properties from the workflowfile

        % Load the manager settings from the workflowfile
        workflowfile = obj.coord.workflowfile;
        if ~isfile(workflowfile)
            fprintf('⚠ No workflowfile found at: %s\n', workflowfile)
            return
        end
        load(workflowfile, 'mgr')

        % Set the manager data
        if exist('mgr', 'var')
            for property = string(fieldnames(mgr)')
                if strcmp(property, 'coord')
                    continue    % The manager receives the coordinator handle in the constructor, so we don't want to overwrite it
                end
                obj.(property) = mgr.(property);
            end
        end
    end

    function save_properties(obj)
        %SAVE_PROPERTIES Saves all manager properties to the workflowfile, except the COORD handle

        % Get the manager data (except for 'coord')
        for property = string(properties(obj)')
            if ~ismember(property, {'coord'})
                mgr.(property) = obj.(property);
            end
        end

        workflowfile = obj.coord.workflowfile;
        [~,~] = mkdir(fileparts(workflowfile));
        if isfile(workflowfile)
            save(workflowfile, 'mgr', '-append')
        else
            save(workflowfile, 'mgr')
        end
    end

    function start_workflow(obj, subjects, sessions)
        %START_WORKFLOW For each deliverable, asks the responsible team worker to fetch it. Logs the screen output in a diary.
        %
        % Inputs:
        %   SUBJECTS - String array with subject names (e.g. "sub-01") for which the workflow should be executed. Default is all subjects in the BIDS layout
        %   SESSIONS - String array with session names (e.g. "ses-01") that additionally restricts the selection to entries with a matching subject.session. Default is all sessions
        %
        % Examples:
        %   mgr.start_workflow()                                % Starts the workflow for all subjects and sessions
        %   mgr.start_workflow(["sub-01", "sub-02"])            % Starts the workflow for subjects sub-01 and sub-02 only (all their sessions)
        %   mgr.start_workflow("sub-01", "ses-01")              % Starts the workflow for sub-01/ses-01 only
        %   mgr.start_workflow([], "ses-01")                    % Starts the workflow for session ses-01 of all subjects

        arguments
            obj
            subjects string = "";
            sessions string = "";
        end

        % Start a diary to log the screen output
        logdir = fullfile(obj.coord.outputdir, 'logs');
        [~,~]  = mkdir(logdir);
        diary(fullfile(logdir, 'diary_workflow.txt'))
        diary_off = onCleanup(@() diary('off'));

        if isempty(obj.coord.deliverables)
            disp('❌ The list of deliverables is empty, there is nothing to do')
            return
        end

        % Parse the subjects and sessions for which the workflow should be executed
        sel = true(size(obj.coord.BIDS.subjects));
        if strlength(subjects)
            sel = false(size(obj.coord.BIDS.subjects));
            for subject = subjects(:)'
                sel(strcmp({obj.coord.BIDS.subjects.name}, subject)) = true;
            end
        end
        if strlength(sessions)
            keep = false(size(obj.coord.BIDS.subjects));
            for session = sessions(:)'
                keep(strcmp({obj.coord.BIDS.subjects.session}, session)) = true;
            end
            sel = sel & keep;
        end
        subjects = obj.coord.BIDS.subjects(sel);
        if isempty(subjects)
            disp('❌ No subjects/sessions found for the requested selection, there is nothing to do')
            return
        end

        % Save the config and workflow data, so that the workflow can be resumed later
        obj.coord.get_config(obj.coord.config);
        obj.coord.save_properties(obj.coord.workflowfile)
        obj.save_properties()

        % Avoid issues with persistent memory locks of the qsublist function
        if obj.coord.config.General.useHPC.value
            ws = warning('off', 'MATLAB:DELETE:DeletedFileFromPackage');
            restore = onCleanup(@() warning(ws));
            cleanup = onCleanup(@() qsublist('killall'));
            batch = obj.getbatch();         % -> qsubfeval()
            if mislocked('qsublist') && obj.interactive
                switch questdlg(sprintf('You have old/unreturned qsub(feval) jobs in memory,\nprobably caused by previous crashes, that may cause issues.\n\nCan I cleanup the bookkeeping?'), ...
                                'Locked qsublist detected', 'Yes', 'No', 'Cancel', 'Yes')
                case {'', 'Cancel'}
                    return
                case 'Yes'
                    munlock('qsublist')
                    clear('qsublist')   % TODO: make this less brutal by only clearing the submitted jobs
                end
            end
        end

        % Check if there are still lock-files around from previous crashes
        lockfiles = [dir(fullfile(obj.coord.workdir, '**', '*.lock'));
                     dir(fullfile(replace(obj.coord.workdir, 'SEPIA', 'QuIDBBIDS'), '**', '*.lock'))];  % Hacking in SEPIA's deviant workdir
        if ~isempty(lockfiles)
            fprintf('🔒 Found %d existing lockfile(s)\n', length(lockfiles))
            if obj.interactive
                sample = fullfile(lockfiles(1).folder, lockfiles(1).name);
                answer = questdlg(sprintf('Found %d existing lockfile(s), probably caused by previous crashes. Here is a sample:\n\n..%s:\n%s\n\nShall I clean them up?', ...
                    length(lockfiles), extractAfter(sample, 'derivatives'), fileread(sample)), 'Lockfiles detected', 'Yes', 'No', 'Yes');
                if strcmp(answer, 'Yes')
                    lockfiles = fullfile({lockfiles.folder}, {lockfiles.name});
                    fprintf('🔓 Deleting %d existing lockfile(s)\n', length(lockfiles))
                    delete(lockfiles{:})
                end
            end
        end

        % Check if our team is up-to-date
        if ~all(isfield(obj.team, obj.coord.deliverables))
            obj.update_team()
        end

        % Clear old worker error/warning logs
        for member = obj.team_members()
            for suffix = ["warnings", "errors"]
                for logfile = dir(fullfile(obj.coord.outputdir, 'logs', member, sprintf('sub-*_%s.log', suffix)))'
                    delete(fullfile(logfile.folder, logfile.name))
                end
            end
        end

        % Delete the workitems from the forced workers and their downstream dependencies (so that they will be re-made)
        if ~isempty(obj.force)
            workers    = fieldnames(obj.coord.resumes);
            BIDSW      = bids.layout(char(obj.coord.workdir), use_schema=false, index_dependencies=false, verbose=false);
            forcedflow = obj.draw_workflow(true);       % Recreate the workflow graph if it was closed by the user
            exportgraphics(get(findall(groot,Tag='workflow_graph'),'Parent'), regexprep(obj.coord.workflowfile, "(.*)\.mat$", "$1.png"))
            for node = forcedflow'
                if ismember(node, workers)
                    depworker = obj.coord.resumes.(node).handle(obj.coord.BIDS, struct(), obj.coord.config);
                    if (depworker.workdir ~= obj.coord.workdir) && isfolder(depworker.workdir)  % The worker uses a custom workdir (e.g. for SEPIA) -> index it
                        BIDSW_ = bids.layout(char(depworker.workdir), use_schema=false, index_dependencies=false, verbose=false);
                    else
                        BIDSW_ = BIDSW;
                    end
                    for workitem = depworker.makes
                        items  = replace(erase(bids.query(BIDSW_, 'data', depworker.bidsfilter.(workitem)),'.gz'),'.nii','.*');   % TODO: Fix BIDSW for QSMWorker, which uses a custom workdir
                        del    = false(size(items));            % Delete only the items of the selected subjects/sessions
                        subses = obj.sub_ses(subjects) + "_";
                        for i = 1:numel(items)
                            [~, name] = fileparts(items{i});
                            del(i) = any(startsWith(name, subses));
                        end
                        if any(del)
                            fprintf('🗑️ Deleting %s -> %s items from the workdir\n', depworker.name, workitem)
                            delete(items{del})
                        end
                    end
                end
            end
        end

        % Dispatch the workers
        fprintf("\n============= Starting workflow at %s =============\n", datetime('now'))
        for product = obj.coord.deliverables      % TODO: sort such that MEGREprepWorker deliverables (if any) are fetched first
            Worker = obj.team.(product).handle;
            name   = obj.team.(product).name;
            jobIDs = dictionary();
            for subject = subjects

                % Skip if we are not at the modality level, i.e. at the subject level while sessions are present
                if ~ismember("anat", fieldnames(subject)) || isempty(subject.anat)
                    continue
                end

                % Ask the worker to fetch the deliverable for this subject
                args = {obj.coord.BIDS, subject, obj.coord.config, obj.coord.workdir, obj.coord.outputdir, obj.team};
                if isempty(Worker(args{:}).collect(product))
                    fprintf('▶ Manager dispatched %s to make the "%s" deliverable for %s/%s\n', name, product, subject.name, subject.session)  % The wide Unicode character may not display correctly in all environments
                    if obj.coord.config.General.useHPC.value
                        jobIDs(obj.sub_ses(subject)) = qsubfeval(Worker, args{:}, product, obj.coord.config.General.HPC.value{:}, 'batch', batch);  % NB: deliverables are passed directly instead of calling fetch()
                    elseif obj.coord.config.General.useParallel.value
                        jobIDs(obj.sub_ses(subject)) = parfeval(Worker, 0, args{:}, product);
                    else
                        Worker(args{:}).fetch(product);      % TODO: Catch the work done (at some point)
                    end
                else
                    fprintf('⏭️ The %s "%s" deliverable has already been made for %s/%s\n', name, product, subject.name, subject.session)
                end
            end

            % Monitor the progress of the workers until all work is done and report any errors or warnings
            obj.monitor_progress(product, jobIDs)

            % Copy the deliverables to the output directory
            obj.copy_to_outputdir(Worker(args{:}), product, subjects)
        end
        fprintf("============= Finished workflow at %s =============\n\n", datetime('now'))
    end

    function forcedflow = draw_workflow(obj, newaxes)
        %DRAW_WORKFLOW Creates a workflow graph and stores it in the object.
        % 
        % DRAW_WORKFLOW displays a bipartite graph where:
        %   - Blue nodes represent workers (labelled by their NAME property)
        %   - Green nodes represent workitems
        %   - Orange nodes represent deliverables (final requested workitems)
        %   - Edges from workers to workitems show what each worker produces (makes)
        %   - Edges from workitems to workers show what each worker needs
        %   - Edges in deliverable upstream subtrees are thicker
        %   - Forced downstream edges are highlighted by dashes
        %
        % Clicking on a node brings up popup-menus for enforcing the associated worker or setting deliverables
        %
        % Inputs:
        %   NEWAXES    - A boolean indicating whether to create a new workflow graph. Default = false
        %
        % Returns:
        %   FORCEDFLOW - String array with the names of the workers and workitems that are downstream of the forced workers

        arguments
            obj
            newaxes logical = false
        end

        if isempty(obj.workflow.Nodes)
            forcedflow = strings(1,0);
            return
        end

        % Find the downstream nodes of the forced workers
        workers    = fieldnames(obj.coord.resumes);
        forcedflow = [];
        for worker = obj.force
            prunedflow = obj.workflow;
            for node = string(prunedflow.Nodes.Name)'
                if ~ismember(node, workers) && indegree(prunedflow, node) > 1   % If it's not a worker, then it must be a workitem
                    for parent = prunedflow.predecessors(node)'
                        if ismember(parent, fieldnames(obj.team)) && ~strcmp(parent, obj.team.(node).name) % Remove the edge if the parent worker is not preferred
                            prunedflow = rmedge(prunedflow, parent, node);
                        end
                    end
                end
            end
            forcedflow = unique([forcedflow; bfsearch(prunedflow, worker)]);
        end

        % Highlight the forcedflow edges
        if newaxes || any(isvalid(findall(groot, Tag='workflow_graph')))

            % Start with a new workflow
            obj.draw_workflow_()

            % Re-fetch the graph handle (drawing deleted the old one) and highlight the edges
            H = findall(groot, Tag='workflow_graph');
            L = findall(ancestor(H,'Figure'), Type='Legend');
            if ~isempty(forcedflow)
                [s, t] = findedge(obj.workflow);
                idx    = ismember(obj.workflow.Nodes.Name(s), forcedflow);
                highlight(H, s(idx), t(idx), LineStyle=':')

                % Add a legend title for the newly forced edges
                L.Title.String     = ['{\bf--} Forced      ', char(160)];    % Extra (non-breaking) spaces are a hack as title doesn't support HorizontalAlignment = 'left'
                L.Title.FontWeight = 'normal';
            else
                L.Title.String     = '';
            end
        end
    end

end


methods (Access = private)

    function draw_workflow_(obj)
        %DRAW_WORKFLOW() Draw dependency graph with workers and workitems without highlighted force
        %
        % DRAW_WORKFLOW displays a bipartite graph where:
        %   - Blue nodes represent workers (labelled by their NAME property)
        %   - Green nodes represent workitems
        %   - Orange nodes represent deliverables (final requested workitems)
        %   - Edges from workers to workitems show what each worker produces (makes)
        %   - Edges from workitems to workers show what each worker needs
        %   - Edges in deliverable upstream subtrees are thicker
        %
        % Clicking on a node brings up a popup-menu for enforcing the associated worker
        %
        % Sets:
        %   OBJ.WORKFLOW - MATLAB digraph object representing the workflow graph with all workers and workitems

        if isempty(fieldnames(obj.team))
            disp('⚠ No team data found, cannot draw workflow graph')  % The wide Unicode character may not display correctly in all environments
            obj.workflow = digraph();
            return
        end

        % Collect all unique workers and workitems
        workers     = {};
        workerNames = strings(1,0);
        workitems   = strings(1,0);
        for item = string(fieldnames(obj.team))'
            worker             = obj.team.(item);
            workers{end+1}     = worker;                                    %#ok<AGROW>
            workerNames(end+1) = worker.name;                               %#ok<AGROW>
            workitems          = [workitems worker.makes() worker.needs];   %#ok<AGROW>
        end
        [workerNames, idx] = unique(workerNames, 'stable');
        workers            = workers(idx);
        workitems          = unique(workitems(workitems ~= ""));

        % Build edges = [source_idx, target_idx]
        edges    = [];
        nWorkers = length(workerNames);
        for i = 1:nWorkers
            
            % Edges from worker to workitems it makes
            for item = workers{i}.makes
                edges(end+1, :) = [i, nWorkers + find(workitems == item)];      %#ok<AGROW>
            end
            
            % Edges from workitems it needs to worker
            for item = workers{i}.needs
                edges(end+1, :) = [nWorkers + find(workitems == item), i];      %#ok<AGROW>
            end
        end

        % Build node lists for the graph (workers come first, then workitems)
        nodes = [workerNames, workitems];

        % Create the workflow graph
        obj.workflow = digraph(edges(:,1), edges(:,2), [], nodes);

        % Identify nodes in upstream subtree of deliverables using graph traversal
        deliverableNodes = nWorkers + find(ismember(workitems, obj.coord.deliverables));
        upstream = flipedge(obj.workflow);
        deliverableTree = false(size(nodes));
        for d = deliverableNodes
            deliverableTree(bfsearch(upstream, d)) = true;
        end

        % Select edges to highlight: highlight the preferred worker only when multiple workers produce the same workitem.
        highlightTree = deliverableTree(edges(:,2));                                % Indexing outgoing edges(:,2) includes all edges
        for node = find(indegree(obj.workflow) > 1 & (1:numel(nodes))' > nWorkers)' % Find workitems made by multiple workers
            workitem = workitems(node - nWorkers);
            for edge = find(edges(:,2) == node)'                                    % Find all incoming edges to this workitem
                if ~ismember(workitem, fieldnames(obj.team)) || ...                 % Remove incoming edges from (unneeded) non-deliverables and from non-preferred workers
                    ~strcmp(workerNames(edges(edge,1)), obj.team.(workitem).name)
                    highlightTree(edge) = false;
                end
            end
        end

        % Node types: 1=worker(blue), 2=workitem(green), 3=deliverable(orange), 4=raw/deriv(grey)
        nodeTypes                                                             = ones(size(nodes));
        nodeTypes(nWorkers+1:end)                                             = 2;
        nodeTypes(deliverableNodes)                                           = 3;
        nodeTypes(nWorkers + find(startsWith(workitems, ["raw_", "deriv_"]))) = 4;

        % Plot the workflow graph
        A = findall(groot, Tag='workflow_axes');
        if isempty(A)
           A = axes(Tag='workflow_axes');
        end
        H = plot(A, obj.workflow, ...
                 NodeLabel    = ["  " + workerNames, " " + workitems], ...       % Add spaces as node labels overlap with markers in the digraph plot
                 Layout       = 'layered', ...
                 NodeCData    = nodeTypes, ...
                 MarkerSize   = [12 * ones(size(workerNames)), 10 * ones(size(workitems))], ...
                 NodeFontSize = 8, ...
                 LineWidth    = 1.5, ...
                 ArrowSize    = 10, ...
                 Interpreter  = 'none', ...
                 Tag          = 'workflow_graph');
        addlistener(H, 'Hit', @(src, event) obj.editprops(src, event));
        A.Tag  = 'workflow_axes';           % Restore the axes tag (plot removes it)
        blue   = [0.16 0.5 0.73];           % = RTD blue #2980B9
        green  = [0 0.8 0];
        orange = [1 0.6 0];
        grey   = [0.7 0.7 0.7];
        colormap(A, [blue; green; orange; grey])
        title(A, 'Workflow graph')
        text(A, 0.5, 0.98, 'Hover over items for help, click on a worker to force recomputing its output', ...
             Units='normalized', HorizontalAlignment='center', VerticalAlignment='top', FontSize=10, Color=[0.5 0.5 0.5])

        % Add datatips for the workers and workitems
        H.DataTipTemplate.Interpreter = 'none';
        H.DataTipTemplate.DataTipRows = dataTipTextRow('', qb.workers.help(nodes));

        % Highlight edges in deliverable subtrees
        highlight(H, ...
                  edges(highlightTree, 1), ...
                  edges(highlightTree, 2), ...
                  EdgeColor=[0.5 0.5 0.5], LineWidth=3)     % highlight makes the specified EdgeColor lighter

        % Add a custom legend
        hold(A, 'on')
        plot(A, NaN, NaN, 'o', MarkerFaceColor=grey)
        plot(A, NaN, NaN, 'o', MarkerFaceColor=blue)
        plot(A, NaN, NaN, 'o', MarkerFaceColor=green)
        plot(A, NaN, NaN, 'o', MarkerFaceColor=orange)
        legend(A, '', 'Raw data', 'Workers', 'Workitems', 'Deliverables', Location='best')
        hold(A, 'off')
    end

    function editprops(obj, src, event)
        
        % Find the node that is closest to the clickpoint, but not too far away
        [dist, nodeIdx] = min((src.XData - event.IntersectionPoint(1)).^2 + (src.YData - event.IntersectionPoint(2)).^2);
        if dist > 0.25^2
            return
        end

        % Show a popup menu for the clicked node
        nodeName = obj.workflow.Nodes.Name{nodeIdx};
        if ismember(nodeName, obj.coord.catalog())  % Add/remove the workitem from the deliverables list
            switch questdlg("Do you want '" + nodeName + "' to be a workflow deliverable?", 'Set/unset deliverable')
                case 'Yes'
                    obj.coord.deliverables = [obj.coord.deliverables, nodeName];
                case 'No'
                    obj.coord.deliverables(obj.coord.deliverables == nodeName) = [];
            end
            % Rebuild the team for the new deliverable list and redraw the workflow graph
            obj.update_team();
        elseif contains(nodeName, "Worker")         % Add/remove the Worker node from the force-list
            switch questdlg("Do you want to force recomputing the output of: " + nodeName, 'Set/unset force')
                case 'Yes'
                    obj.force = [obj.force, nodeName];
                case 'No'
                    obj.force(obj.force == nodeName) = [];
            end
        end
    end

    function copy_to_outputdir(obj, worker, deliverable, subjects)
        %COPY_TO_OUTPUTDIR Copies the deliverables from the workdir to the outputdir

        arguments
            obj
            worker      qb.workers.Worker
            deliverable string
            subjects    struct
        end
        
        labels = extractAfter({subjects.name}, 'sub-');
        BIDSW  = bids.layout(char(worker.workdir), filter=struct(sub={labels}), use_schema=false, index_dependencies=false, verbose=false);
        for source = string(bids.query(BIDSW, 'data', worker.bidsfilter.(deliverable)))'
            target = bids.File(char(source));
            target.entities.tag = char(worker.config.General.tag);
            target.path = fullfile(obj.coord.outputdir, target.bids_path, target.filename);
            worker.logger.info('-> Saving "%s" deliverable as: %s', deliverable, target.path)
            qb.utils.copybfile(source, target, ismember(worker.name, obj.force))
        end
    end

    function monitor_progress(obj, workitem, jobIDs)
        %MONITOR_PROGRESS Watches over the progress of the workers until all work is done

        arguments
            obj
            workitem {mustBeTextScalar}
            jobIDs   dictionary
        end

        if ~jobIDs.numEntries
            return
        end

        % Launch a dashboard
        dashboard = qb.workers.Dashboard(obj.coord, workitem, jobIDs);

        % Wait until all work is done
        while length(dashboard.work_done()) < length(jobIDs.keys)
            pause(1)
            dashboard.update()
        end

        % Report any errors or warnings
        dashboard.has_warnings(true);
        dashboard.has_errors(true);

        % Close the dashboard
        if isvalid(dashboard.fig)
            close(dashboard.fig)
        end
    end

    function subses = sub_ses(obj, subject)
        % Parses the sub-#_ses-# prefix from BIDS.subjects item(s)
        subses = replace(erase(string({subject.path}), [obj.coord.BIDS.pth filesep]), filesep, '_');
    end

    function selectworker(obj, workitem)
        % Helper function for CREATE_TEAM to select a worker for this (non-regexp) workitem and make him/her the "preferred worker"

        workers = obj.team.(workitem);
        if isscalar(workers)
            return
        end

        % Check if there is exactly one preferred worker. If not, ask the user to select one.
        if obj.interactive
            if sum([workers.preferred]) > 1
                error('QuIDBBIDS:Workers:MultiplePreferred', "Found multiple preferred workers for workitem '%s'", workitem)
            elseif ~any([workers.preferred])
                chosen = qb.GUI.selectworker(workers, workitem);
                if chosen
                    workers(chosen).preferred = true;
                else
                    return
                end
            end
        end

        % Keep the preferred worker only
        obj.team.(workitem) = workers([workers.preferred]);
        
        if length(obj.team.(workitem)) ~= 1
            error('QuIDBBIDS:WorkItem:InvalidCount', "Expected only a single workitem, but got %d", length(obj.team.(workitem)))
        end
    end

    function batch = getbatch(~)
        % GETBATCH returns an incrementing number that can be used to distinguish subsequent QSUBFEVAL calls

        persistent batch_

        if isempty(batch_)
            batch_ = 0;
        end
        batch_ = batch_ + 1;
        batch = batch_;
    end

end

end
