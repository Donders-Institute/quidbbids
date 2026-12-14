classdef WorkflowPanel < handle
% WORKFLOWPANEL - Main GUI for setting up and running a workflow


properties
    Fig
    coord
    InfoTable
end

methods
    
    function obj = WorkflowPanel(coord)
        % Constructor for building the workflow control panel
        arguments
            coord    qb.workers.Coordinator
        end
        
        obj.coord = coord;

        % Close all old QuIDBBIDS figures
        for H = findall(groot, Tag='workflow_axes')'
            close(ancestor(H, 'Figure'))
        end

        % Create a GUI figure
        obj.Fig = uifigure(Name=['Workflow Control Panel - ' coord.BIDS.pth], Position=[200 200 900 560]);

        % Main grid
        mainGrid               = uigridlayout(obj.Fig, [2 2]);
        mainGrid.RowHeight     = {'1x', 'fit'};
        mainGrid.ColumnWidth   = {100, '1x'};
        mainGrid.ColumnSpacing = 20;
        mainGrid.Padding       = [20 20 20 10];   % [left bottom right top]

        % Config buttons
        buttonGrid = uigridlayout(mainGrid, [6 1], RowHeight = {'fit', 'fit', 'fit', 'fit', 'fit', 'fit'});
        uibutton(buttonGrid, Text='🔍 Inclusion', Enable='on',  ButtonPushedFcn=@(~,~) obj.edit_inclusion(),   Tooltip='Edit the raw BIDS inclusion filter');
        uibutton(buttonGrid, Text='🛒 Catalog',   Enable='on',  ButtonPushedFcn=@(~,~) obj.set_deliverables(), Tooltip='Select deliverables from the workitems catalog');
        uibutton(buttonGrid, Text='🔧 Config',    Enable='off', ButtonPushedFcn=@(~,~) obj.edit_config(),      Tooltip='Edit worker configurations');
        uibutton(buttonGrid, Text='📂 Outputdir', Enable='off', ButtonPushedFcn=@(~,~) obj.outputdir(),        Tooltip='Set the directory where output data will be saved');
        uibutton(buttonGrid, Text='📂 Workdir',   Enable='off', ButtonPushedFcn=@(~,~) obj.workdir(),          Tooltip='Set the directory where working data will be saved');
        uibutton(buttonGrid, Text='↺ Reset',      Enable='off', ButtonPushedFcn=@(~,~) obj.reset_config(),     Tooltip='Clear all deliverables and reset the workflow graph');

        % Workflow
        uiaxes(mainGrid, Tag='workflow_axes', XTick=[], YTick=[], Box='on');

        % Control buttons
        buttonGrid = uigridlayout(mainGrid, [3 1], RowHeight = {'fit', 'fit', 'fit'});
        uibutton(buttonGrid, Text='📂 Load', Enable='on',  ButtonPushedFcn=@(~,~) obj.load_workflow(),  Tooltip='Load previously saved workflow settings');
        uibutton(buttonGrid, Text='💾 Save', Enable='off', ButtonPushedFcn=@(~,~) obj.save_workflow(),  Tooltip='Save your workflow settings');
        uibutton(buttonGrid, Text='▶ Start', Enable='off', ButtonPushedFcn=@(~,~) obj.start_workflow(), Tooltip='Save and start the workflow');

        % Info table in the lower-right cell (4th child of the 2x2 grid -> auto-placed in row 2, column 2).
        infoGrid      = uigridlayout(mainGrid, [1 1]);      % This helps to center the table in the cell
        obj.InfoTable = uitable(infoGrid, RowName=[], ColumnName=[], ColumnWidth={'fit', 'auto'}, Tooltip='Summary of the BIDS dataset and workflow settings');

        % Redraw the full workflow in the GUI
        coord.get_resumes();

        % Check if we are ready to go
        if ~isempty(coord.deliverables)
            if isempty(obj.coord.manager)
                obj.coord.get_manager()
            end
            set(findobj(obj.Fig, Type='uibutton', Enable='off'), Enable='on')
            obj.coord.manager.draw_workflow(true);
        end

        obj.update_info()
    end

    function set_deliverables(obj)
        % Callback for Catalog button
        
        % Get new deliverables
        olddeliverables = obj.coord.deliverables;
        obj.coord.set_deliverables()
        if isequal(olddeliverables, obj.coord.deliverables)
            return
        end

        % Update the workflow manager and enable the GUI buttons
        if isempty(obj.coord.manager)
            obj.coord.get_manager()                % A new manager may load a saved team from the workflowfile
        end
        obj.coord.manager.update_team(true);       % (Re)build the team for the current deliverables and redraw the workflow in the GUI
        set(findobj(obj.Fig, Type='uibutton', Enable='off'), Enable='on')
        obj.update_info()
    end

    function outputdir(obj)
        % Callback for Outputdir button
        
        % Get the new output directory
        olddir = obj.coord.outputdir;
        newdir = uigetdir(olddir, 'Select output directory');
        if isequal(olddir, newdir) || isempty(newdir)
            return
        end
        obj.coord.outputdir = string(newdir);

        % Rename or initialize the output directory
        if isempty(dir(fullfile(olddir, 'sub-*'))) && isempty(dir(fullfile(olddir, 'logs')))
            rename(olddir, newdir)
        elseif ~isfile(fullfile(newdir, 'dataset_description.json'))
            bids.init(newdir, 'is_derivative', true)
            copyfile(fullfile(olddir, 'dataset_description.json'), newdir)
            copyfile(fullfile(olddir, 'code'), newdir)
        end
        obj.update_info()
    end

    function workdir(obj)
        % Callback for Workdir button
        
        % Get the new work directory
        olddir = obj.coord.workdir;
        newdir = uigetdir(olddir, 'Select work directory');
        if isequal(olddir, newdir) || isempty(newdir)
            return
        end
        obj.coord.workdir = string(newdir);

        % Rename or initialize the work directory
        if isempty(dir(fullfile(olddir, 'sub-*')))
            rename(olddir, newdir)
        elseif ~isfile(fullfile(newdir, 'dataset_description.json'))
            bids.init(newdir, 'is_derivative', true)
            copyfile(fullfile(olddir, 'dataset_description.json'), newdir)
        end
        obj.update_info()
    end

    function reset_config(obj)
        % Callback for Reset button
        set(findobj(obj.Fig, Type='uibutton', Enable='on'        ), Enable='off')
        set(findobj(obj.Fig, Type='uibutton', Text='🔍 Inclusion'), Enable='on')
        set(findobj(obj.Fig, Type='uibutton', Text='🛒 Catalog'  ), Enable='on')
        set(findobj(obj.Fig, Type='uibutton', Text='📂 Load'     ), Enable='on')
        obj.coord.deliverables = [];
        obj.coord.manager      = [];
        obj.coord.config       = obj.coord.get_config();
        obj.coord.resumes      = obj.coord.get_resumes();
        obj.update_info()
    end
    
    function load_workflow(obj)
        % Callback for Load button

        % Check for an empty manager (e.g. after reset_config)
        if isempty(obj.coord.manager)
            obj.coord.get_manager()
        end

        % Load the workflow properties from the saved file
        obj.coord.load_properties()
        obj.coord.manager.load_properties()

        % Redraw the workflow graph in the GUI
        obj.coord.manager.draw_workflow(true);
        set(findobj(obj.Fig, Type='uibutton', Enable='off'), Enable='on')
        obj.update_info()
    end
    
    function save_workflow(obj)
        % Callback for Save button
        obj.coord.save_properties()
        obj.coord.manager.save_properties()
    end

    function start_workflow(obj)
        % Callback for Start button
        
        % Disable user interaction
        set(findobj(obj.Fig, Type='uibutton', Enable='on'), Enable='off')
        cleanup = onCleanup(@() set(findobj(obj.Fig, Type='uibutton', Enable='off'), Enable='on'));
        dlg = helpdlg('Starting the workflow', 'Please wait...⌛');

        % Start the workflow
        obj.coord.manager.start_workflow()
        if isvalid(dlg), close(dlg), end
        uialert(obj.Fig, 'The workflow has completed', 'QuIDBBIDS info', Icon='info')
    end

    function edit_inclusion(obj)
        % Callback for Inclusion button
        
        % Disable the button until done
        button = findobj(obj.Fig, Type='uibutton', Text='🔍 Inclusion');
        button.Enable = 'off';
        cleanup = onCleanup(@() set(button, Enable='on'));
        
        % Call the coordinator method
        obj.coord.edit_inclusion()
        obj.update_info()
    end

    function edit_config(obj)
        % Callback for Config button
        
        % Disable the button until done
        button = findobj(obj.Fig, Type='uibutton', Text='🔧 Config');
        button.Enable = 'off';
        cleanup = onCleanup(@() set(button, Enable='on'));
        
        % Call the coordinator method
        obj.coord.edit_config()
    end

    function update_info(obj)
        %UPDATE_INFO Refreshes the Dataset tab with a summary of the BIDS dataset and workflow settings
        c = obj.coord;
        obj.InfoTable.Data = [
            "Subjects [Sessions]", sprintf("%d [%d]", numel(c.BIDS.subjects), numel(c.BIDS.sessions))
            "Deliverables",        join(c.deliverables, ", ")
            "Outputdir",           c.outputdir + "   (tag='" + c.config.General.tag.value + "')"
            "Workdir",             c.workdir];
    end

end

end
