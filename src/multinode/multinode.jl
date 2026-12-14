# REopt®, Copyright (c) Alliance for Sustainable Energy, LLC. See also https://github.com/NREL/REopt.jl/blob/master/LICENSE.

function Multinode_Model(Multinode_Settings::Dict{String, Any})
    # The main function to run all parts of the multinode model

    StartTime_EntireModel = now() # Record the start time for the computation
    TimeStamp = Dates.format(now(), "mm-dd-yyyy")*"_"*Dates.format(now(), "HH-MM")
    time_results = Dict()

    Multinode_Settings_for_BAU = deepcopy(Multinode_Settings)
    Multinode_Settings = deepcopy(Multinode_Settings)
   
    Multinode_Inputs = REopt.MultinodeInputs(; REopt.dictkeys_tosymbols(Multinode_Settings)...)

    print("\n Preparing the electric loads")
    Start_time_prepare_electric_loads = now()
    PrepareElectricLoads(Multinode_Inputs)
    milliseconds, prepare_electric_loads_time_minutes = CalculateComputationTime(Start_time_prepare_electric_loads)
    time_results["Step $(length(keys(time_results))+1): prepare_electric_loads_time_minutes"] = prepare_electric_loads_time_minutes   

    print("\n Preparing the REopt inputs")
    REopt_inputs_combined = PrepareREoptInputs(Multinode_Inputs, time_results)
    print("\n Completed preparing the REopt inputs")

    m_outagesimulator = "empty"
    #model = "empty"
    model_BAU = "empty"
    model_diagnostics_bus_voltage_violations = "empty"
    
    if Multinode_Inputs.model_type == "PowerModelsDistribution"
        print("\n Running data checks \n")        
        RunDataChecks(Multinode_Inputs, REopt_inputs_combined)
        
        PMD_number_of_timesteps = length(Multinode_Inputs.PMD_time_steps)

        REopt_Results, PMD_Results, DataFrame_PMD_LineFlow_Summary, 
            PMD_Dictionary_LineFlow_Power_Series, DataDictionaryForEachNode, 
            LineInfo_PMD, REoptInputs_Combined, data_eng, data_math_mn, pm, 
            line_upgrade_options_each_line, line_upgrade_results, load_phase_dictionary, 
            gen_ind_e_to_REopt_node, REopt_gen_ind_e, connections, connections_upstream, 
            connections_downstream = 
            build_run_and_process_results(Multinode_Inputs, REopt_inputs_combined, PMD_number_of_timesteps, TimeStamp, time_results; allow_upgrades = true)

        time_results["Step $(length(keys(time_results))+1): model_solve_time_minutes"] = round(JuMP.solve_time(pm.model)/60, digits = 2)  
        GC.gc()
        print("\n Completed running the build_run_and_process_results function")

        if REopt_Results == "N/A"
            @warn "The optimization did not return an optimal solution. Returning the failed model with all other outputs set to \"N/A\"."
            ComputationTime_EntireModel_Milliseconds, ComputationTime_EntireModel_Minutes = CalculateComputationTime(StartTime_EntireModel)
            time_results["ComputationTime_EntireModel_Minutes"] = ComputationTime_EntireModel_Minutes
            return "N/A", pm.model, "N/A", "N/A"
        end

        if Multinode_Inputs.model_transformer_upgrades
            transformer_upgrade_options_each_transformer = CreateDictionaryOfTransformerUpgradeOptions(Multinode_Inputs, data_eng)
            transformer_upgrade_results = Process_Transformer_Upgrades(pm.model, transformer_upgrade_options_each_transformer)
        else
            transformer_upgrade_options_each_transformer = "N/A"
            transformer_upgrade_results = "N/A"
        end

        if Multinode_Inputs.run_resilience_simulator
            resilience_results = Dict([])
            resilience_simulator_results_for_plotting = Dict([])
            outage_survival_results_dictionary = Dict([])
            outage_start_timesteps_dictionary = Dict([])
            resilience_simulator_start_time = now() # The total time includes all of the resilience scenarios
            for resilience_scenario in keys(Multinode_Inputs.resilience_scenarios)
                
                resilience_results[resilience_scenario], single_model_resilience_simulator, resilience_simulator_time_minutes, resilience_simulator_results_for_plotting[resilience_scenario], outage_survival_results_dictionary[resilience_scenario], outage_start_timesteps_dictionary[resilience_scenario] = run_resilience_simulator(Multinode_Inputs.resilience_scenarios[resilience_scenario], DataDictionaryForEachNode, REopt_inputs_combined, Multinode_Inputs, TimeStamp, LineInfo_PMD, line_upgrade_options_each_line, line_upgrade_results, REoptInputs_Combined; transformer_upgrade_results = transformer_upgrade_results)
                time_results["Step $(length(keys(time_results))+1): resilience_simulator_time_minutes for $(resilience_scenario)"] = resilience_simulator_time_minutes
                
            end
            resilience_simulator_time_milliseconds, resilience_simulator_time_minutes = CalculateComputationTime(resilience_simulator_start_time) # The time for all of the scenarios, which is reported in the results summary
        else
            resilience_results = Dict(["NoOutagesTested" => Dict(["Not evaluated" => "Not evaluated"])])
            single_model_resilience_simulator = "N/A"
            resilience_simulator_time_minutes = "N/A"
            resilience_simulator_results_for_plotting = "N/A"
            outage_survival_results_dictionary = "N/A"
            outage_start_timesteps_dictionary = "N/A"
        end 

        if Multinode_Inputs.run_BAU_case
            print("\n Running the BAU case")
            Multinode_Settings_No_Techs = SetTechSizesForBAU(Multinode_Settings_for_BAU)
            Multinode_Inputs_No_Techs = REopt.MultinodeInputs(; REopt.dictkeys_tosymbols(Multinode_Settings_No_Techs)...)
            PrepareElectricLoads(Multinode_Inputs_No_Techs)
            REopt_inputs_combined_No_Techs = PrepareREoptInputs(Multinode_Inputs_No_Techs, Dict()) # The REopt inputs for the BAU case are generated from the inputs without the technologies
            
            Resilience_Results_No_Techs = Dict(["NoOutagesTested" => Dict(["Not evaluated" => "Not evaluated"])])
            
            REopt_Results_BAU, PMD_Results_No_Techs, DataFrame_PMD_LineFlow_Summary_No_Techs, 
                PMD_Dictionary_LineFlow_Power_Series_No_Techs, DataDictionaryForEachNode_No_Techs, 
                LineInfo_PMD_No_Techs, REoptInputs_Combined_No_Techs, data_eng_No_Techs, 
                data_math_mn_No_Techs, pm_No_Techs, line_upgrade_options_each_line_NoTechs, 
                line_upgrade_results_NoTechs, load_phase_dictionary_NoTechs, gen_ind_e_to_REopt_node_noTechs, 
                REopt_gen_ind_e_noTechs, connections_noTechs, connections_upstream_noTechs, 
                connections_downstream_noTechs = build_run_and_process_results(Multinode_Inputs_No_Techs, REopt_inputs_combined_No_Techs, PMD_number_of_timesteps, TimeStamp, time_results; allow_upgrades=false, BAU_case=true)
            
            GC.gc()

            model_BAU = pm_No_Techs.model # The BAU model is used for the solve time and is returned with the results

            if REopt_Results_BAU == "N/A"
                @warn "The BAU case did not solve to optimality, so the net present value will not be calculated."
                system_results_BAU = "none"
            else
                ComputationTime_EntireModel = "N/A"
                system_results_BAU, _ = REopt.Results_Compilation(pm_No_Techs.model, REopt_Results_BAU, PMD_Results_No_Techs, Resilience_Results_No_Techs, Multinode_Inputs_No_Techs, DataFrame_PMD_LineFlow_Summary_No_Techs, PMD_Dictionary_LineFlow_Power_Series_No_Techs, TimeStamp, ComputationTime_EntireModel; system_results_BAU = "", data_eng = data_eng_No_Techs)
                time_results["Step $(length(keys(time_results))+1): BAU_model_solve_time_minutes"] = round(JuMP.solve_time(model_BAU)/60, digits = 2)
            end
            print("\n Completed running the BAU case")
        else
            system_results_BAU = "none"
            REopt_Results_BAU = "none"
            model_BAU = "none"
        end

        if Multinode_Inputs.allow_bus_voltage_violations  # || Multinode_Inputs.allow_dropped_load_in_main_optimization
            print("\n Processing the model diagnostics for bus voltage violation")
            model_diagnostics_bus_voltage_violations = process_model_diagnostics_bus_voltage_violations(Multinode_Inputs, pm)
            print("\n Completed processing the model diagnostics for bus voltage violation")
        else
            model_diagnostics_bus_voltage_violations = "N/A"
        end
     
        if Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
            GC.gc()
            print("\n Processing the simple power balance results")
            simple_power_balance_model_results = process_simple_power_balance_results(Multinode_Inputs, pm.model, data_eng, connections, connections_upstream, connections_downstream)
            all_line_powerflow_results = combine_PMD_and_simple_power_balance_results(Multinode_Inputs, pm.model, data_eng, PMD_Dictionary_LineFlow_Power_Series, simple_power_balance_model_results)
            print("\n Completed processing the simple power balance results")
        else
            simple_power_balance_model_results = "The simple power balance model was not used"
            all_line_powerflow_results = combine_PMD_and_simple_power_balance_results(Multinode_Inputs, pm.model, data_eng, PMD_Dictionary_LineFlow_Power_Series, simple_power_balance_model_results)
        end
        print("\n Compiling all the results")
        system_results, DataFrames_of_Results = REopt.Results_Compilation(pm.model, REopt_Results, PMD_Results, resilience_results, Multinode_Inputs, DataFrame_PMD_LineFlow_Summary, PMD_Dictionary_LineFlow_Power_Series, TimeStamp, StartTime_EntireModel; bau_model = model_BAU, system_results_BAU = system_results_BAU, resilience_simulator_time = resilience_simulator_time_minutes, all_line_powerflow_results = all_line_powerflow_results, simple_power_balance_model_results=simple_power_balance_model_results, data_eng = data_eng)
        if line_upgrade_results isa DataFrame
            DataFrames_of_Results["Results_Line_Upgrade_Summary"] = line_upgrade_results
        end
        if transformer_upgrade_results isa DataFrame
            DataFrames_of_Results["Results_Transformer_Upgrade_Summary"] = transformer_upgrade_results
        end

        # Summarize the line flow violations
        if Multinode_Inputs.allow_line_flow_constraint_violations
            line_flow_violation_results = process_line_flow_violation_results(Multinode_Inputs, pm.model, LineInfo_PMD)
            DataFrames_of_Results["Line_Flow_Violation_Summary"] = LineFlowViolationDataFrame(line_flow_violation_results)
        else
            line_flow_violation_results = "N/A"
        end

        # Summarize the transformer power violations
        if Multinode_Inputs.allow_transformer_power_violation
            transformer_power_violation_results = process_transformer_power_violation_results(Multinode_Inputs, pm.model)
            DataFrames_of_Results["Transformer_Power_Violation_Summary"] = TransformerPowerViolationDataFrame(transformer_power_violation_results)
        else
            transformer_power_violation_results = "N/A"
        end

        ComputationTime_EntireModel_Milliseconds, ComputationTime_EntireModel_Minutes = CalculateComputationTime(StartTime_EntireModel)
        time_results["ComputationTime_EntireModel_Minutes"] = ComputationTime_EntireModel_Minutes
        
        # Compile output data into a dictionary to return from the dictionary
        CompiledResults = Dict([("System_Results", system_results),
                                ("System_Results_BAU", system_results_BAU),
                                ("DataFrames_of_Results", DataFrames_of_Results), # The dataframes of results (can be saved as csv files by the user in their analysis script)
                                ("DataDictionaryForEachNode", DataDictionaryForEachNode),
                                ("Multinode_Inputs", Multinode_Inputs), 
                                ("Dictionary_LineFlow_Power_Series", all_line_powerflow_results), 
                                ("PMD_results", PMD_Results),
                                ("PMD_line_power_flow_results", PMD_Dictionary_LineFlow_Power_Series),
                                ("simple_power_balance_model_line_power_flow_results", simple_power_balance_model_results),
                                ("PMD_data_eng", data_eng),
                                ("REopt_results", REopt_Results),
                                ("REopt_results_BAU", REopt_Results_BAU),
                                ("Resilience_Results", resilience_results),
                                ("DataFrame_LineFlow_Summary", DataFrame_PMD_LineFlow_Summary),
                                ("Computation_Time_Data", time_results),
                                ("Line_Info_PMD", LineInfo_PMD),
                                ("pm", pm), # This can be a very large variable and it can be slow to load
                                ("line_upgrade_options", line_upgrade_options_each_line),
                                ("line_upgrade_results", line_upgrade_results),
                                ("transformer_upgrade_options", transformer_upgrade_options_each_transformer),
                                ("transformer_upgrade_results", transformer_upgrade_results),
                                ("single_resilience_simulator_model", single_model_resilience_simulator),
                                ("data_math_mn", data_math_mn),
                                ("model_diagnostics_bus_voltage_violations", model_diagnostics_bus_voltage_violations),
                                ("line_flow_violation_results", line_flow_violation_results),
                                ("transformer_power_violation_results", transformer_power_violation_results),
                                ("load_phase_dictionary", load_phase_dictionary),
                                ("gen_ind_e_to_REopt_node", gen_ind_e_to_REopt_node),
                                ("REopt_gen_ind_e", REopt_gen_ind_e),
                                #("FromREopt_Dictionary_Node_Data_Series", Dictionary_Node_Data_Series) 
                                ])
        
        if Multinode_Inputs.generate_dictionary_for_plotting
            data_dictionary_for_plots = Dict([
                            ("voltage_plot_time_step", 1), # The default is 1, but the user can update this value after this dictionary is returned from the Multinode_Model function
                            ("Multinode_Inputs", Multinode_Inputs),
                            ("outage_survival_results", outage_survival_results_dictionary),
                            ("outage_start_timesteps_checked", outage_start_timesteps_dictionary),
                            ("TimeStamp", TimeStamp),
                            #("OutageLength_TimeSteps_Input", OutageLength_TimeSteps_Input),
                            #("m_outagesimulator_dictionary", m_outagesimulator_dictionary),
                            ("DataDictionaryForEachNode", DataDictionaryForEachNode),
                            ("CompiledResults", CompiledResults),
                            ("REoptInputs_Combined", REoptInputs_Combined),
                            ("substation_power_flow", value.(pm.model[Symbol("dvSubstationPowerFlow")]).data),
                            ("resilience_simulator_results_for_plotting", resilience_simulator_results_for_plotting)
                        ])
        else
            data_dictionary_for_plots = "N/A"
        end
        print("\n Completed compiling all the results")
    else
        throw(@error("The model_type input, $(Multinode_Inputs.model_type), is not valid. The only option currently available is \"PowerModelsDistribution\"."))
    end
       
    return CompiledResults, pm.model, model_BAU, data_dictionary_for_plots
end


function PrepareElectricLoads(Multinode_Inputs)
    # Prepare the electric loads
    REopt_inputs_all_nodes = Multinode_Inputs.REopt_inputs_list

    # Prepare loads for using with the outage simulator, if the fraction method is used for determining the critical load
    if  Multinode_Inputs.critical_load_method == "Fraction"
        load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method = Dict([])
        for REopt_inputs in REopt_inputs_all_nodes
            load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method[string(REopt_inputs["Site"]["node"])] = deepcopy( REopt_inputs["ElectricLoad"]["loads_kw"] ) # The outage simulator looks up the nodes as strings
        end
        Multinode_Inputs.load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method = load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method
    else
        Multinode_Inputs.load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method = ""
    end
    
    # If substation outages are defined in the optimization, set the loads to the critical loads during the outages. 
    grid_outage_timesteps = GridOutageTimeStepsFromResilienceScenarios(Multinode_Inputs.resilience_scenarios)
    if !isempty(grid_outage_timesteps)
        for i in 1:length(Multinode_Inputs.REopt_inputs_list)
            if sum(Multinode_Inputs.REopt_inputs_list[i]["ElectricLoad"]["loads_kw"]) > 0 # only apply the critical load fraction if there is a load on the node

                node = Multinode_Inputs.REopt_inputs_list[i]["Site"]["node"]

                # Check that the critical load inputs for the node are defined
                if Multinode_Inputs.critical_load_method == "Fraction"
                    if !(string(node) in keys(Multinode_Inputs.critical_load_fraction))
                        throw(@error("Node $(node) is not listed in the critical_load_fraction dictionary"))
                    end
                elseif Multinode_Inputs.critical_load_method == "TimeSeries"
                    if !(string(node) in keys(Multinode_Inputs.critical_load_timeseries))
                        throw(@error("Node $(node) is not listed in the critical_load_timeseries dictionary"))
                    end
                elseif Multinode_Inputs.critical_load_method != "N/A" # With "N/A", the loads are not changed during the outages
                    throw(@error("Invalid method for generating a critical load was provided"))
                end
                
                load_segment_initial = deepcopy(Multinode_Inputs.REopt_inputs_list[i]["ElectricLoad"]["loads_kw"])
                for outage_timestep in grid_outage_timesteps
                    if Multinode_Inputs.critical_load_method == "Fraction"
                        Multinode_Inputs.REopt_inputs_list[i]["ElectricLoad"]["loads_kw"][outage_timestep] = Multinode_Inputs.critical_load_fraction[string(node)] * load_segment_initial[outage_timestep]
                    elseif Multinode_Inputs.critical_load_method == "TimeSeries"
                        Multinode_Inputs.REopt_inputs_list[i]["ElectricLoad"]["loads_kw"][outage_timestep] = Multinode_Inputs.critical_load_timeseries[string(node)][outage_timestep]
                    end
                end
            end
        end
    end
end


function build_run_and_process_results(Multinode_Inputs, REopt_inputs_combined, PMD_number_of_timesteps, timestamp, time_results; allow_upgrades=false, BAU_case=false)
    # Function to build the model, run the model, and process results

    # Empty these variables from any previous contents
    pm = nothing
    data_math_mn = nothing
    data_eng = nothing

    combined_REopt_inputs = REopt_inputs_combined
    
    pm, data_math_mn, data_eng = Create_PMD_Model_For_REopt_Integration(Multinode_Inputs, PMD_number_of_timesteps, time_results; combined_REopt_inputs = combined_REopt_inputs, BAU_case = BAU_case)
        
    LineInfo_PMD, data_math_mn, REoptInputs_Combined, 
        pm, load_phase_dictionary, gen_ind_e_to_REopt_node, 
        REopt_gen_ind_e, line_upgrade_options_each_line, 
        connections, connections_upstream, connections_downstream = Build_REopt_and_Link_To_PMD(pm, Multinode_Inputs, REopt_inputs_combined, data_math_mn, data_eng; allow_upgrades=allow_upgrades)
    
    GC.gc()

    add_objective(pm, Multinode_Inputs, REoptInputs_Combined)

    results, TerminationStatus = Run_REopt_PMD_Model(pm, Multinode_Inputs, timestamp)
    
    GC.gc()

    if TerminationStatus != "OPTIMAL"
        @warn "Optimization did not solve to optimality (status: $(TerminationStatus)). Skipping results processing and returning the failed model."
        return "N/A", "N/A", "N/A", "N/A", "N/A", "N/A", REoptInputs_Combined, data_eng, "Value not saved", pm, "N/A", "N/A", "N/A", "N/A", "N/A", "N/A", "N/A", "N/A"
    end

    REopt_Results, PMD_Results, DataDictionaryForEachNode, Dictionary_LineFlow_Power_Series, DataFrame_LineFlow_Summary, line_upgrade_results = Results_Processing_REopt_PMD_Model(pm.model, results, data_math_mn, REoptInputs_Combined, Multinode_Inputs, timestamp, time_results; allow_upgrades=allow_upgrades, line_upgrade_options_each_line = line_upgrade_options_each_line, BAU_case=BAU_case)
    
    print("\n Completed the build_run_and_process_results step")

    if !(Multinode_Inputs.include_additional_outputs_into_the_combined_results_dictionary)
        data_math_mn = "Value not saved"
    end

    return REopt_Results, PMD_Results, DataFrame_LineFlow_Summary, Dictionary_LineFlow_Power_Series, DataDictionaryForEachNode, LineInfo_PMD, REoptInputs_Combined, data_eng, data_math_mn, pm, line_upgrade_options_each_line, line_upgrade_results, load_phase_dictionary, gen_ind_e_to_REopt_node, REopt_gen_ind_e, connections, connections_upstream, connections_downstream
end


function create_list_of_upgradable_lines(Multinode_Inputs)
    # Create a list lines that are upgradable (a line is upgradable if it is listed in the locations of any of the upgrade options). 
    # The names are lowercase because the names of the lines in PMD are lowercase
    lines_for_upgrades = []
    for i in keys(Multinode_Inputs.line_upgrade_options)
        append!(lines_for_upgrades, lowercase.(string.(Multinode_Inputs.line_upgrade_options[i]["locations"]))) 
    end
    lines_for_upgrades = unique(lines_for_upgrades)

    return lines_for_upgrades
end


function ExistingLineAmps(line_data, data_eng)
    # Note: This function was generated with the assistance of AI.
    PowerModelsDistribution._apply_linecode!(line_data, data_eng)
    if !haskey(line_data, "cm_ub") || ismissing(line_data["cm_ub"]) || isempty(line_data["cm_ub"])
        return Inf
    end
    return Float64(minimum(line_data["cm_ub"]))
end


function CreateDictionaryOfLineUpgradeOptions(Multinode_Inputs, existing_line_amps)
    # Note: This function was generated with the assistance of AI.
    
    lines_for_upgrades = create_list_of_upgradable_lines(Multinode_Inputs)
    
    line_upgrade_options_each_line = Dict([])

    for line in lines_for_upgrades
        line_upgrade_options_each_line[line] = Dict([("max_amperage", [existing_line_amps[line]]),
                                                     ("cost_per_length", [0.0]),
                                                     ("option_name", ["existing line"])
                                                     #("rvalues", [Multinode_Inputs.line_upgrade_options[i]["rvalues"]]),
                                                     #("xvalues", [Multinode_Inputs.line_upgrade_options[i]["xvalues"]])
                                                    ])
        for i in sort(collect(keys(Multinode_Inputs.line_upgrade_options)), by = string)
            if line in lowercase.(string.(Multinode_Inputs.line_upgrade_options[i]["locations"]))
                push!(line_upgrade_options_each_line[line]["max_amperage"], Multinode_Inputs.line_upgrade_options[i]["max_amps"])
                push!(line_upgrade_options_each_line[line]["cost_per_length"], Multinode_Inputs.line_upgrade_options[i]["cost_per_meter"])
                push!(line_upgrade_options_each_line[line]["option_name"], string(i))
                #push!(line_upgrade_options_each_line[line_name]["rvalues"], Multinode_Inputs.line_upgrade_options[i]["rvalues"])
                #push!(line_upgrade_options_each_line[line_name]["xvalues"], Multinode_Inputs.line_upgrade_options[i]["xvalues"])
            end
        end
    end

    return line_upgrade_options_each_line
end


function CheckLineUpgradeOptions(Multinode_Inputs, data_eng)
    # Note: This function was generated with the assistance of AI.
    if isempty(Multinode_Inputs.line_upgrade_options)
        @warn "model_line_upgrades is true, but the line_upgrade_options are empty, so there are no lines that can be upgraded."
        return
    end

    lines_in_data_eng = Dict(lowercase(string(name)) => line_data for (name, line_data) in get(data_eng, "line", Dict()))
    options_below_existing = Dict{String, Vector{String}}()

    for option_name in sort(collect(keys(Multinode_Inputs.line_upgrade_options)), by = string)
        option = Multinode_Inputs.line_upgrade_options[option_name]
        for key in ["locations", "max_amps", "cost_per_meter"]
            if !haskey(option, key)
                throw(@error("The line upgrade option \"$(option_name)\" does not have the key \"$(key)\". Each line upgrade option needs the keys \"locations\", \"max_amps\", and \"cost_per_meter\"."))
            end
        end
        if !(option["max_amps"] isa Real) || option["max_amps"] <= 0
            throw(@error("The max_amps of the line upgrade option \"$(option_name)\" must be a number greater than zero. Note that the existing line from the dss file is automatically an option at no cost, so it does not need to be defined as an option."))
        end
        if !(option["cost_per_meter"] isa Real) || option["cost_per_meter"] < 0
            throw(@error("The cost_per_meter of the line upgrade option \"$(option_name)\" must be a number that is not negative."))
        end
        if isempty(option["locations"])
            throw(@error("The line upgrade option \"$(option_name)\" does not list any locations."))
        end

        for line_name in option["locations"]
            lowercase_name = lowercase(string(line_name))
            if !haskey(lines_in_data_eng, lowercase_name)
                throw(@error("The line \"$(line_name)\" in the locations of the line upgrade option \"$(option_name)\" is not a line in the PMD network. The lines in the network are: $(sort(collect(keys(lines_in_data_eng))))"))
            end
            existing_amps = ExistingLineAmps(lines_in_data_eng[lowercase_name], data_eng)
            if !isfinite(existing_amps)
                throw(@error("The line \"$(line_name)\" does not have a current rating (emergamps) in the PMD network, so the line can't be upgraded. Please define the emergamps of the line (or its linecode) in the dss file."))
            end
            if option["max_amps"] == existing_amps && option["cost_per_meter"] == 0
                throw(@error("The line upgrade option \"$(option_name)\" has the same max_amps ($(existing_amps)) as the existing line \"$(line_name)\" and a cost_per_meter of 0. The existing line from the dss file is automatically an option at no cost, so please remove this option (or this line from its locations)."))
            end
            if option["max_amps"] < existing_amps
                push!(get!(options_below_existing, string(option_name), String[]), "$(lowercase_name) ($(existing_amps) A)")
            end
        end
    end

    for (option_name, lines) in options_below_existing
        @warn "The line upgrade option \"$(option_name)\" has fewer amps (max_amps = $(Multinode_Inputs.line_upgrade_options[option_name]["max_amps"])) than the existing line for these lines: $(lines). The option would not be an upgrade, and it would not be chosen because it costs more and carries less than the existing line."
    end
end


function DeenergizedLinesFromResilienceScenario(resilience_scenario)
    # Note: this function was generated with the assistance of AI.
    return lowercase.(string.(collect(get(resilience_scenario, "deenergized_lines", String[]))))
end


function DeenergizedTransformersFromResilienceScenario(resilience_scenario)
    # Note: this function was generated with the assistance of AI.
    return lowercase.(string.(collect(get(resilience_scenario, "deenergized_transformers", String[]))))
end


function DeenergizedGenerationAndStorageFromResilienceScenario(resilience_scenario)
    # Note: this function was generated with the assistance of AI.
    deenergized_assets = get(resilience_scenario, "deenergized_energy_generation_and_storage", Dict())
    return Dict(lowercase(string(node)) => string.(collect(assets)) for (node, assets) in deenergized_assets)
end


function NodesIsolatedFromSubstation(Multinode_Inputs, data_eng, deenergized_lines; deenergized_transformers = String[])
    # Note: this function was generated with the assistance of AI.
    # Returns the (lowercase) names of the REopt nodes that don't have a path to the substation node when the deenergized_lines and deenergized_transformers are removed from the network, and that did have a path 
    # with all of the lines and transformers in place. The paths go through lines, switches, and transformers. Transformers that connect the same busses in parallel keep the connection unless all of them are de-energized.
    function reachable_busses(excluded_lines, excluded_transformers)
        neighbors = Dict{String, Vector{String}}()
        add_edge(a, b) = (push!(get!(neighbors, a, String[]), b); push!(get!(neighbors, b, String[]), a))
        for (name, line) in data_eng["line"]
            lowercase(string(name)) in excluded_lines && continue
            add_edge(lowercase(string(line["f_bus"])), lowercase(string(line["t_bus"])))
        end
        for (_, switch) in get(data_eng, "switch", Dict())
            add_edge(lowercase(string(switch["f_bus"])), lowercase(string(switch["t_bus"])))
        end
        for (transformer_name, transformer) in get(data_eng, "transformer", Dict())
            lowercase(string(transformer_name)) in excluded_transformers && continue
            transformer_busses = lowercase.(string.(transformer["bus"]))
            for bus in transformer_busses[2:end]
                add_edge(transformer_busses[1], bus)
            end
        end

        start = lowercase(string(Multinode_Inputs.substation_node))
        reachable = Set([start])
        queue = [start]
        while !isempty(queue)
            bus = popfirst!(queue)
            for neighbor in get(neighbors, bus, String[])
                if !(neighbor in reachable)
                    push!(reachable, neighbor)
                    push!(queue, neighbor)
                end
            end
        end
        return reachable
    end

    reachable_with_all_lines = reachable_busses(String[], String[])
    reachable_without_lines = reachable_busses(deenergized_lines, deenergized_transformers)

    isolated_nodes = String[]
    for node_inputs in Multinode_Inputs.REopt_inputs_list
        node = lowercase(string(node_inputs["Site"]["node"]))
        if (node in reachable_with_all_lines) && !(node in reachable_without_lines)
            push!(isolated_nodes, node)
        end
    end
    return sort(isolated_nodes)
end


function CheckDeenergizedLines(Multinode_Inputs, data_eng)
    # Note: this function was generated with the assistance of AI.
    # Checks the "deenergized_lines" of the resilience scenarios. Each is a vector of names of lines in the dss file (the names are not case sensitive, and transformers are not lines). 
    # The scenario needs the applicable_timesteps_in_optimization for the main optimization. A warning lists the REopt nodes that would not be connected to the substation.
    lowercase_lines_in_network = lowercase.(string.(collect(keys(data_eng["line"]))))
    lowercase_transformers_in_network = lowercase.(string.(collect(keys(get(data_eng, "transformer", Dict())))))
    total_number_of_time_steps = Int(8760 * Multinode_Inputs.time_steps_per_hour)

    for scenario_name in sort(collect(keys(Multinode_Inputs.resilience_scenarios)), by = string)
        scenario = Multinode_Inputs.resilience_scenarios[scenario_name]
        if haskey(scenario, "deenergized_lines") && !(scenario["deenergized_lines"] isa AbstractVector)
            throw(@error("The deenergized_lines of resilience scenario \"$(scenario_name)\" must be a vector of line names."))
        end
        if haskey(scenario, "deenergized_transformers") && !(scenario["deenergized_transformers"] isa AbstractVector)
            throw(@error("The deenergized_transformers of resilience scenario \"$(scenario_name)\" must be a vector of transformer names."))
        end
        deenergized_lines = DeenergizedLinesFromResilienceScenario(scenario)
        deenergized_transformers = DeenergizedTransformersFromResilienceScenario(scenario)
        if isempty(deenergized_lines) && isempty(deenergized_transformers)
            continue
        end

        scenario_timesteps = FlattenTimeSteps(scenario["applicable_timesteps_in_optimization"])
        if minimum(scenario_timesteps) < 1 || maximum(scenario_timesteps) > total_number_of_time_steps
            throw(@error("In the resilience scenario \"$(scenario_name)\", the applicable_timesteps_in_optimization must be between 1 and the total number of time steps, which is $(total_number_of_time_steps)"))
        end

        # Check the de-energized distribution lines
        if length(unique(deenergized_lines)) != length(deenergized_lines)
            throw(@error("The deenergized_lines of resilience scenario \"$(scenario_name)\" list the same line more than once: $(deenergized_lines)"))
        end
        for line in deenergized_lines
            if !(line in lowercase_lines_in_network)
                throw(@error("\"$(line)\" in the deenergized_lines of resilience scenario \"$(scenario_name)\" is not a line in the PMD network. The lines in the network are: $(sort(lowercase_lines_in_network))"))
            end
        end

        # Check the de-energized transformers
        if length(unique(deenergized_transformers)) != length(deenergized_transformers)
            throw(@error("The deenergized_transformers of resilience scenario \"$(scenario_name)\" list the same transformer more than once: $(deenergized_transformers)"))
        end
        for transformer in deenergized_transformers
            if !(transformer in lowercase_transformers_in_network)
                throw(@error("\"$(transformer)\" in the deenergized_transformers of resilience scenario \"$(scenario_name)\" is not a transformer in the PMD network. The transformers in the network are: $(sort(lowercase_transformers_in_network))"))
            end
        end

        # In the time steps that use the simple power balance model, the transformers that connect the same busses in parallel on the same phase share one flow variable. So the model can't de-energize only some of them
        # in those time steps. (In the PMD time steps, each transformer is modeled separately, so any of them can be de-energized.)
        if !isempty(deenergized_transformers) && Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
            scenario_time_steps_with_simple_power_balance = setdiff(scenario_timesteps, FlattenTimeSteps(Multinode_Inputs.PMD_time_steps))
            if !isempty(scenario_time_steps_with_simple_power_balance)
                transformers_for_each_line_and_phase = Dict{Tuple{String, Int}, Vector{String}}()
                for (transformer_name, transformer) in get(data_eng, "transformer", Dict())
                    _, phases = TransformerRatingPerPhaseKw(transformer)
                    for phase in phases
                        push!(get!(transformers_for_each_line_and_phase, (TransformerLineName(transformer), phase), String[]), lowercase(string(transformer_name)))
                    end
                end
                for ((transformer_line, phase), transformers_on_line) in transformers_for_each_line_and_phase
                    de_energized_on_line = intersect(transformers_on_line, deenergized_transformers)
                    if !isempty(de_energized_on_line) && length(de_energized_on_line) < length(transformers_on_line)
                        throw(@error("In resilience scenario \"$(scenario_name)\", the de-energized transformer(s) $(de_energized_on_line) are in parallel with the transformer(s) $(setdiff(transformers_on_line, de_energized_on_line)) on phase $(phase) (between the same busses, $(transformer_line)), and only some of them are de-energized. In the time steps that are not modeled with PMD (the simple power balance model), the parallel transformers share one power flow variable, so de-energizing only some of them is not supported. To fix this, either de-energize all of the parallel transformers, or define PMD time steps (PMD_time_steps) for all of the time steps of this scenario's applicable_timesteps_in_optimization, because PMD models each transformer separately."))
                    end
                end
            end
        end

        if lowercase(Multinode_Inputs.substation_line) in deenergized_lines
            @warn "The substation line, $(Multinode_Inputs.substation_line), is de-energized in resilience scenario \"$(scenario_name)\", so no power can flow between the substation and the facility meter node."
        end

        isolated_nodes = NodesIsolatedFromSubstation(Multinode_Inputs, data_eng, deenergized_lines; deenergized_transformers = deenergized_transformers)
        if !isempty(isolated_nodes)
            @warn "In resilience scenario \"$(scenario_name)\", the de-energized lines and transformers disconnect these REopt nodes from the substation: $(isolated_nodes). The model will be infeasible unless the technologies at the isolated nodes (and the batteries or generators connected to them) can serve their loads."
        end
    end
end


function CheckDeenergizedGenerationAndStorage(Multinode_Inputs)
    # Note: this function was generated with the assistance of AI.
    valid_assets = ["PV", "Wind", "Generator", "ElectricStorage"]
    total_number_of_time_steps = Int(8760 * Multinode_Inputs.time_steps_per_hour)
    inputs_of_each_node = Dict(lowercase(string(node_inputs["Site"]["node"])) => node_inputs for node_inputs in Multinode_Inputs.REopt_inputs_list)

    for scenario_name in sort(collect(keys(Multinode_Inputs.resilience_scenarios)), by = string)
        scenario = Multinode_Inputs.resilience_scenarios[scenario_name]
        if !haskey(scenario, "deenergized_energy_generation_and_storage")
            continue
        end
        deenergized_assets = scenario["deenergized_energy_generation_and_storage"]
        if !(deenergized_assets isa AbstractDict)
            throw(@error("The deenergized_energy_generation_and_storage of resilience scenario \"$(scenario_name)\" must be a dictionary. Each entry is the name of a REopt node and a vector of the assets at the node, for example Dict([(\"node_5\", [\"PV\", \"ElectricStorage\"])])."))
        end
        if isempty(deenergized_assets)
            continue
        end

        if !haskey(scenario, "applicable_timesteps_in_optimization") || isempty(scenario["applicable_timesteps_in_optimization"])
            throw(@error("The resilience scenario \"$(scenario_name)\" has de-energized generation and storage assets, so it needs the key \"applicable_timesteps_in_optimization\"."))
        end
        scenario_timesteps = FlattenTimeSteps(scenario["applicable_timesteps_in_optimization"])
        if minimum(scenario_timesteps) < 1 || maximum(scenario_timesteps) > total_number_of_time_steps
            throw(@error("In the resilience scenario \"$(scenario_name)\", the applicable_timesteps_in_optimization must be between 1 and the total number of time steps, which is $(total_number_of_time_steps)"))
        end

        for (node, assets) in deenergized_assets
            lowercase_node = lowercase(string(node))
            if !haskey(inputs_of_each_node, lowercase_node)
                throw(@error("The node \"$(node)\" in the deenergized_energy_generation_and_storage of resilience scenario \"$(scenario_name)\" is not a REopt node. The REopt nodes are: $(sort(collect(keys(inputs_of_each_node))))"))
            end
            if !(assets isa AbstractVector)
                throw(@error("The assets of node \"$(node)\" in the deenergized_energy_generation_and_storage of resilience scenario \"$(scenario_name)\" must be a vector of strings, for example [\"PV\", \"ElectricStorage\"]."))
            end
            if length(unique(assets)) != length(assets)
                throw(@error("The assets of node \"$(node)\" in the deenergized_energy_generation_and_storage of resilience scenario \"$(scenario_name)\" list the same asset more than once: $(assets)"))
            end
            for asset in assets
                if !(asset in valid_assets)
                    throw(@error("\"$(asset)\" in the deenergized_energy_generation_and_storage of resilience scenario \"$(scenario_name)\" (node \"$(node)\") is not a valid asset. The valid assets are: $(valid_assets)"))
                end
                if !haskey(inputs_of_each_node[lowercase_node], asset)
                    throw(@error("The asset \"$(asset)\" is in the deenergized_energy_generation_and_storage of resilience scenario \"$(scenario_name)\", but node \"$(node)\" does not have a \"$(asset)\" defined in its REopt inputs."))
                end
            end
        end
    end
end


function AddZeroPowerForDeenergizedGenerationAndStorage(m, REoptInputs_Combined, deenergized_assets, REoptTimeSteps)
    # Note: this function was generated with the assistance of AI.
    # Fixes the power transfer of the de-energized assets to zero during the REoptTimeSteps input into the function. 
    for p in REoptInputs_Combined
        node = lowercase(string(p.s.site.node))
        if !haskey(deenergized_assets, node)
            continue
        end
        _n = "_"*string(p.s.site.node)

        for asset in deenergized_assets[node]
            for ts in REoptTimeSteps
                if asset in p.techs.all
                    @constraint(m, m[Symbol("dvRatedProduction"*_n)][asset, ts] == 0)
                elseif asset in p.s.storage.types.elec
                    @constraint(m, m[Symbol("dvDischargeFromStorage"*_n)][asset, ts] == 0)
                    @constraint(m, m[Symbol("dvGridToStorage"*_n)][asset, ts] == 0)
                    for t in p.techs.all
                        @constraint(m, m[Symbol("dvProductionToStorage"*_n)][asset, t, ts] == 0)
                    end
                    for u in p.export_bins_by_storage[asset]
                        @constraint(m, m[Symbol("dvStorageToGrid"*_n)][asset, u, ts] == 0)
                    end
                end
            end
        end
    end
end


function model_line_upgrades(pm, Multinode_Inputs, LineInfo, data_eng)
    # Function for modeling line upgrades

    lines_for_upgrades = create_list_of_upgradable_lines(Multinode_Inputs)

    print("\n The lines for upgrades are: $(lines_for_upgrades) ")

    # Define variables for the line cost and line max amps
    @variable(pm.model, line_cost[lines_for_upgrades] >= 0 )
    @variable(pm.model, line_max_amps[lines_for_upgrades] >= 0)
    
    line_upgrade_options_each_line = CreateDictionaryOfLineUpgradeOptions(Multinode_Inputs, ExistingLineAmpsFromDataEng(data_eng, Multinode_Inputs))

    for line in lines_for_upgrades

        number_of_entries = length(line_upgrade_options_each_line[line]["max_amperage"])
        dv = "Bin"*line
        pm.model[Symbol(dv)] = @variable(pm.model, [1:number_of_entries], base_name=dv, Bin)
        line_length = data_eng["line"][line]["length"] 

        @constraint(pm.model, pm.model[:line_max_amps][line] == sum(pm.model[Symbol(dv)][i]*line_upgrade_options_each_line[line]["max_amperage"][i] for i in 1:number_of_entries))
        @constraint(pm.model, pm.model[:line_cost][line] == line_length * sum(pm.model[Symbol(dv)][i]*line_upgrade_options_each_line[line]["cost_per_length"][i] for i in 1:number_of_entries))
        @constraint(pm.model, sum(pm.model[Symbol(dv)][i] for i in 1:number_of_entries) == 1)

        # Constraint for limiting the power flow through line xxxx to the line_max_amps variable constrained
        i = LineInfo[line]["index"]
        line_to_neutral_voltage_kv = LineInfo[line]["line_to_neutral_voltage_kv"] # From the PMD model, so the user does not need to enter a voltage
        # Based off of code in line 470 of PMD's src>core>constraint_template
        timestep = 1 # collect the network configuration information from timestep 1, which assumes that the network is not changing (fair to assume with the REopt integration)
        branch = PowerModelsDistribution.ref(pm, timestep, :branch, i)
        f_bus = branch["f_bus"]
        t_bus = branch["t_bus"]
        f_connections = branch["f_connections"]
        t_connections = branch["t_connections"]
        f_idx = (i, f_bus, t_bus)
        t_idx = (i, t_bus, f_bus)
        
        if Multinode_Inputs.display_information_during_modeling_run
            print("\n The f_idx for line $(line) is $(f_idx)")
            print("\n The t_idx for line $(line) is $(t_idx)")
        end

        for PMD_time_step in 1:length(Multinode_Inputs.PMD_time_steps)
            p_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :p, f_idx)[c] for c in f_connections]
            p_to = [PowerModelsDistribution.var(pm, PMD_time_step, :p, t_idx)[c] for c in t_connections]
            
            # The vectors are indexed by position, and the power flow on every phase of the line is limited. The limit for each phase is the current rating multiplied by the line-to-neutral voltage from the PMD model
            for k in eachindex(p_fr)
                @constraint(pm.model, p_fr[k] <= pm.model[:line_max_amps][line] * line_to_neutral_voltage_kv)
                @constraint(pm.model, p_fr[k] >= -pm.model[:line_max_amps][line] * line_to_neutral_voltage_kv)
            end

            for k in eachindex(p_to)
                @constraint(pm.model, p_to[k] <= pm.model[:line_max_amps][line] * line_to_neutral_voltage_kv) 
                @constraint(pm.model, p_to[k] >= -pm.model[:line_max_amps][line] * line_to_neutral_voltage_kv) 
            end
        end
    end
    
    return pm, line_upgrade_options_each_line
end


function TransformerLineName(transformer)
    # The name of the line that represents the transformer in the simple power balance model
    return "xfmr_line_"*string(transformer["bus"][1])*"_"*string(transformer["bus"][2])
end


function create_list_of_upgradable_transformers(Multinode_Inputs)
    # Create a list of the transformers that are upgradable (a transformer is upgradable if it is listed in the transformers of any of the upgrade options). 
    # The names are lowercase because the names of the transformers in PMD are lowercase
    transformers_for_upgrades = []
    for i in keys(Multinode_Inputs.transformer_upgrade_options)
        append!(transformers_for_upgrades, lowercase.(string.(Multinode_Inputs.transformer_upgrade_options[i]["transformers"])))
    end
    transformers_for_upgrades = unique(transformers_for_upgrades)

    return transformers_for_upgrades
end


function ExistingTransformerKva(transformer, data_eng)
    # The nominal power rating (sm_nom, in kVA) of the first winding of a transformer in the dss file (the existing transformer). Returns Inf if the transformer does not have a rating.
    PowerModelsDistribution._apply_xfmrcode!(transformer, data_eng) # The rating can come from the transformer's xfmrcode
    has_rating = haskey(transformer, "sm_nom") && !ismissing(transformer["sm_nom"]) && !isempty(transformer["sm_nom"])
    return has_rating ? Float64(first(transformer["sm_nom"])) : Inf
end


function CreateDictionaryOfTransformerUpgradeOptions(Multinode_Inputs, data_eng)
    # Note: This function was generated with the assistance of AI.
    # Generate a dictionary for the options, organized so that the keys are the transformers and the values are options for each transformer. The first option for each transformer is the existing 
    # transformer in the dss file (at no cost), and the other options are the upgrade options that list the transformer.
    
    transformers_for_upgrades = create_list_of_upgradable_transformers(Multinode_Inputs)
    transformers_in_data_eng = Dict(lowercase(string(name)) => transformer for (name, transformer) in get(data_eng, "transformer", Dict()))

    transformer_upgrade_options_each_transformer = Dict([])

    for transformer_name in transformers_for_upgrades
        transformer = transformers_in_data_eng[transformer_name] # RunDataChecks checks that the transformers are in the network
        number_of_phases = length(filter(x -> x != 4, transformer["connections"][1]))
        transformer_upgrade_options_each_transformer[transformer_name] = Dict([("max_power_kva", [ExistingTransformerKva(transformer, data_eng)]),
                                                                               ("cost_per_transformer", [0.0]),
                                                                               ("option_name", ["existing transformer"]),
                                                                               ("number_of_phases", number_of_phases)])
        for i in sort(collect(keys(Multinode_Inputs.transformer_upgrade_options)), by = string)
            if transformer_name in lowercase.(string.(Multinode_Inputs.transformer_upgrade_options[i]["transformers"]))
                push!(transformer_upgrade_options_each_transformer[transformer_name]["max_power_kva"], Multinode_Inputs.transformer_upgrade_options[i]["max_power_kva"])
                push!(transformer_upgrade_options_each_transformer[transformer_name]["cost_per_transformer"], Multinode_Inputs.transformer_upgrade_options[i]["cost_per_transformer"])
                push!(transformer_upgrade_options_each_transformer[transformer_name]["option_name"], string(i))
            end
        end
    end

    return transformer_upgrade_options_each_transformer
end


function model_transformer_upgrades(pm, Multinode_Inputs, data_eng)
    # Note: This function was generated with the assistance of AI.
    # Function for modeling transformer upgrades. Each upgradable transformer is either the existing transformer or one of the upgrade options. The real power limit of each phase of the transformer is
    # the rating (max_power_kva) divided by the number of phases of the transformer (with a power factor of 1, as in the transformer limits that are applied without upgrades). 
    # The expression for the limit of each phase is saved in pm.model[:TransformerUpgradeRatingKwPerPhase] (with the lowercase names of the transformers as the keys), and the limits are applied in 
    # AddTransformerPowerLimitsToPMDTimesteps (for the PMD time steps) and AddSimplePowerBalanceConstraintsToNonPMDTimesteps (for the simple power balance time steps).

    transformers_for_upgrades = create_list_of_upgradable_transformers(Multinode_Inputs)

    print("\n The transformers for upgrades are: $(transformers_for_upgrades) ")

    # Define variables for the transformer cost and transformer max power
    @variable(pm.model, transformer_cost[transformers_for_upgrades] >= 0 )
    @variable(pm.model, transformer_max_power_kva[transformers_for_upgrades] >= 0)

    transformer_upgrade_options_each_transformer = CreateDictionaryOfTransformerUpgradeOptions(Multinode_Inputs, data_eng)
    pm.model[:TransformerUpgradeRatingKwPerPhase] = Dict{String, Any}()

    for transformer in transformers_for_upgrades

        number_of_entries = length(transformer_upgrade_options_each_transformer[transformer]["max_power_kva"])
        dv = "BinTransformer"*transformer
        pm.model[Symbol(dv)] = @variable(pm.model, [1:number_of_entries], base_name=dv, Bin)

        @constraint(pm.model, pm.model[:transformer_max_power_kva][transformer] == sum(pm.model[Symbol(dv)][i]*transformer_upgrade_options_each_transformer[transformer]["max_power_kva"][i] for i in 1:number_of_entries))
        @constraint(pm.model, pm.model[:transformer_cost][transformer] == sum(pm.model[Symbol(dv)][i]*transformer_upgrade_options_each_transformer[transformer]["cost_per_transformer"][i] for i in 1:number_of_entries))
        @constraint(pm.model, sum(pm.model[Symbol(dv)][i] for i in 1:number_of_entries) == 1)

        pm.model[:TransformerUpgradeRatingKwPerPhase][transformer] = pm.model[:transformer_max_power_kva][transformer] / transformer_upgrade_options_each_transformer[transformer]["number_of_phases"]
    end

    return pm, transformer_upgrade_options_each_transformer
end


function SetElectricStorageMinimumSOCFractionForEachNode(Multinode_Inputs)
    # This function was generated with the assistance of AI
    # The minimum battery state of charge is applied through battery_min_soc_fraction_not_during_resilience_events and 
    # battery_min_soc_fraction_during_grid_resilience_events. REopt's soc_min_fraction input applies to every time step (including grid outages), 
    # so it would override a lower grid outage minimum. Therefore, it is set to 0 unless the user provides a value.
    for i in 1:length(Multinode_Inputs.REopt_inputs_list)
        if "ElectricStorage" in keys(Multinode_Inputs.REopt_inputs_list[i])
            electric_storage_inputs = Multinode_Inputs.REopt_inputs_list[i]["ElectricStorage"]
            if !("soc_min_fraction" in keys(electric_storage_inputs))
                electric_storage_inputs["soc_min_fraction"] = 0.0
            elseif electric_storage_inputs["soc_min_fraction"] != 0.0
                @warn "The ElectricStorage soc_min_fraction for the REopt inputs at position $(i) of REopt_inputs_list is $(electric_storage_inputs["soc_min_fraction"]), which is nonzero. This minimum state of charge applies to all time steps, including grid outages, so it takes precedence over battery_min_soc_fraction_during_grid_resilience_events and battery_min_soc_fraction_not_during_resilience_events when it is larger. Consider setting soc_min_fraction to 0 and using the multinode battery_min_soc_fraction inputs instead."
            end
        end
    end
end


function PrepareREoptInputs(Multinode_Inputs, time_results)  
    # Generate the scenarios, REoptInputs, and list of REoptInputs

    SetElectricStorageMinimumSOCFractionForEachNode(Multinode_Inputs)
       
    print("\n    Creating the REopt scenarios")
    scenarios = Dict([])
    Start_time_prepare_REopt_scenarios = now()
    for i in 1:length(Multinode_Inputs.REopt_inputs_list)
        scenarios[i] = Scenario(Multinode_Inputs.REopt_inputs_list[i])
    end
    milliseconds, time_results["Step $(length(keys(time_results))+1): prepare_REopt_scenarios_time_minutes"] = CalculateComputationTime(Start_time_prepare_REopt_scenarios)
        

    print("\n    Converting the REopt scenarios into the REoptInputs format")
    REoptInputs_dictionary = Dict([])
    Start_time_prepare_REoptInputs = now()
    for i in 1:length(Multinode_Inputs.REopt_inputs_list)
        REoptInputs_dictionary[i] = REoptInputs(scenarios[i])
    end
    milliseconds, time_results["Step $(length(keys(time_results))+1): prepare_REoptInputs_time_minutes"] = CalculateComputationTime(Start_time_prepare_REoptInputs)
      

    print("\n    Compiling the REoptInputs into the same dictionary")
    Start_time_compile_REoptInputs_Into_Same_Dictionary = now()
    REopt_dictionary = [REoptInputs_dictionary[1]]
    for i in 2:length(Multinode_Inputs.REopt_inputs_list)
        push!(REopt_dictionary, REoptInputs_dictionary[i])
    end
    milliseconds, time_results["Step $(length(keys(time_results))+1): compile_REoptInputs_Into_Same_Dictionary"] = CalculateComputationTime(Start_time_compile_REoptInputs_Into_Same_Dictionary)
    
    return REopt_dictionary
end


function LimitTechSizeToExisting!(tech_inputs)
    # Note this function was generated with the assistance of AI.
    # min_kw and max_kw are the capacity added beyond existing_kw, so setting them to zero limits the tech to its existing capacity
    tech_inputs["min_kw"] = 0.0
    tech_inputs["max_kw"] = 0.0
    return tech_inputs
end


function SetTechSizesForBAU(Multinode_Settings)
    # PV and Generator are limited to their existing_kw (and are only included if existing_kw > 0) and ElectricStorage is removed.
    
    Multinode_Settings_No_Techs = deepcopy(Multinode_Settings)
    facilitymeter_node = string(Multinode_Settings["facilitymeter_node"])

    for node_inputs in Multinode_Settings_No_Techs["REopt_inputs_list"]
        is_facilitymeter_node = string(node_inputs["Site"]["node"]) == facilitymeter_node

        if haskey(node_inputs, "PV")
            # Note this if statement was generated with the assistance of AI.
            pv_inputs_is_list = node_inputs["PV"] isa AbstractVector
            pvs = pv_inputs_is_list ? node_inputs["PV"] : [node_inputs["PV"]]
            # The facility meter node always keeps its PV because the export through the facility meter is modeled using the PV export variables
            bau_pvs = [LimitTechSizeToExisting!(pv) for pv in pvs if is_facilitymeter_node || get(pv, "existing_kw", 0.0) > 0]
            if isempty(bau_pvs)
                delete!(node_inputs, "PV")
            else
                node_inputs["PV"] = pv_inputs_is_list ? bau_pvs : only(bau_pvs)
            end
        end

        if haskey(node_inputs, "ElectricStorage")
            delete!(node_inputs, "ElectricStorage")
        end

        if haskey(node_inputs, "Generator")
            # Note this if statement was generated with the assistance of AI.
            if get(node_inputs["Generator"], "existing_kw", 0.0) > 0
                LimitTechSizeToExisting!(node_inputs["Generator"])
            else
                delete!(node_inputs, "Generator")
            end
        end
    end
    
    Multinode_Settings_No_Techs["resilience_scenarios"] = Dict()
    Multinode_Settings_No_Techs["run_resilience_simulator"] = false
    Multinode_Settings_No_Techs["model_line_upgrades"] = false
    Multinode_Settings_No_Techs["model_transformer_upgrades"] = false
    Multinode_Settings_No_Techs["allow_export_beyond_substation"] = false

    return Multinode_Settings_No_Techs
end

# This function is a slight modification to the calc_voltage_bases function in PMD
function calc_voltage_bases(data_model::Dict{String,<:Any}, vbase_sources::Dict{String, <:Any})::Tuple{Dict,Dict}
    return ismath(data_model) ? calc_math_voltage_bases(data_model, vbase_sources) : calc_eng_voltage_bases(data_model, vbase_sources)
end


function ApplyDataEngSettings(data_eng, Multinode_Inputs)
    # Apply several miscellaneous settings to the data_eng dictionary

    data_eng["settings"]["sbase_default"] = 1.0*1E3/data_eng["settings"]["power_scale_factor"] # Set the power base (sbase) equal to 1 kW
    
    data_eng["voltage_source"]["source"]["bus"] = Multinode_Inputs.substation_node # "sourcebus"
    data_eng["settings"]["name"] = "OptimizationModel" 
    
    PowerModelsDistribution.add_bus_absolute_vbounds!(
        data_eng,
        phase_lb_pu = Multinode_Inputs.bus_phase_voltage_lower_bound_per_unit,
        phase_ub_pu = Multinode_Inputs.bus_phase_voltage_upper_bound_per_unit, 
        neutral_ub_pu = Multinode_Inputs.bus_neutral_voltage_upper_bound_per_unit
    )

end


function CheckThatPMDLoadExists(data_eng, load_name, node)
    # This function was generated with the assistance of AI.
    # Each REopt node needs a load with the expected name in the PMD network
    if !haskey(data_eng["load"], load_name)
        throw(@error("The load \"$(load_name)\" for REopt node $(node) is not in the PMD network. The loads in the network are: $(sort(collect(keys(data_eng["load"]))))"))
    end
end


function ApplyLoadProfileToPMDModel(Multinode_Inputs, data_eng, PMD_number_of_timesteps, REopt_nodes; combined_REopt_inputs = "")
    # Apply a timeseries load profile to the PMD model
    
    data_eng["time_series"] = Dict{String,Any}()
    data_eng["time_series"]["normalized_load_profile"] = Dict{String,Any}("replace" => false,
                                                                          "time" => 1:PMD_number_of_timesteps,
                                                                          "values" => zeros(PMD_number_of_timesteps)
                                                                          )

    if Multinode_Inputs.number_of_phases == 1
        for i in REopt_nodes
            CheckThatPMDLoadExists(data_eng, "load$(i)", i)
            data_eng["load"]["load$(i)"]["time_series"] = Dict(
                    "pd_nom"=>"normalized_load_profile",
                    "qd_nom"=> "normalized_load_profile"
            )
        end
    elseif Multinode_Inputs.number_of_phases in [2,3]        
        for p in combined_REopt_inputs
            node = p.s.site.node
            if node in REopt_nodes           
                for phase in p.s.settings.phase_numbers
                    if Multinode_Inputs.display_information_during_modeling_run
                        print("\n Adding PMD load empty time series to REopt node $(node), phase $(phase)")
                    end
                    CheckThatPMDLoadExists(data_eng, "load$(node)_phase$(phase)", node)
                    data_eng["load"]["load$(node)_phase$(phase)"]["time_series"] = Dict(
                            "pd_nom"=>"normalized_load_profile",
                            "qd_nom"=> "normalized_load_profile"
                    )
                end
            end
        end
        print("\n ")
    else
        throw(@error("The number_of_phases in the multinode inputs dictionary $(Multinode_Inputs.number_of_phases) is invalid"))
    end
end


function CreatePMDGenerators(Multinode_Inputs, data_eng, REopt_nodes; combined_REopt_inputs = "")
    # Add a generic PMD generator for each REopt node to the model, in order to be able to connect the REopt and PMD models
    
    data_eng["generator"] = Dict{String, Any}()
    if Multinode_Inputs.number_of_phases == 1
        for e in REopt_nodes
            data_eng["generator"]["REopt_gen_$(e)"] = Dict{String,Any}(
                        "status" => PowerModelsDistribution.ENABLED,
                        "bus" => data_eng["load"]["load$(e)"]["bus"],   
                        "connections" => [data_eng["load"]["load$(e)"]["connections"][1], 4], # Note: From PMD tutorial: "create a generator with the same connection setting."
                        "configuration" => PowerModelsDistribution.WYE,
            )
        end
    elseif Multinode_Inputs.number_of_phases in [2,3]
        for p in combined_REopt_inputs
            e = p.s.site.node

            if e in REopt_nodes
                for phase in p.s.settings.phase_numbers 
                    #print("\n The connections are: ")
                    #print(data_eng["load"]["load$(e)_phase$(phase)"]["connections"])
                    #print("\n")          
                    data_eng["generator"]["REopt_gen_node$(e)_phase$(phase)"] = Dict{String,Any}(
                            "status" => PowerModelsDistribution.ENABLED,
                            "bus" => data_eng["load"]["load$(e)_phase$(phase)"]["bus"],   
                            "connections" => [data_eng["load"]["load$(e)_phase$(phase)"]["connections"][1], 4],  # data_eng["load"]["load$(e)_phase$(phase)"]["connections"][1] will show the phase connection for that load. Does this only work with single phase loads? Note: From PMD tutorial: "create a generator with the same connection setting."
                            "configuration" => PowerModelsDistribution.WYE,
                    )
                end
            end
        end
    else
        throw(@error("The number_of_phases, $(Multinode_Inputs.number_of_phases), is invalid"))
    end
end


function ApplyLineFlowViolationSettingsToDataEng!(data_eng, Multinode_Inputs; resilience_simulator = false)
    # Note: This function was generated with the assistance of AI.
    
    if !Multinode_Inputs.allow_line_flow_constraint_violations || resilience_simulator # The outage simulator does not allow line flow violations
        return
    end

    multiplier = 1 + Multinode_Inputs.allowed_line_flow_fraction_increase

    for (line_name, line_data) in get(data_eng, "line", Dict())
        # The linecode is applied to the line first, so that the current limit from the linecode is on the line
        PowerModelsDistribution._apply_linecode!(line_data, data_eng)
        if haskey(line_data, "cm_ub")
            line_data["cm_ub"] = line_data["cm_ub"] .* multiplier
        end
    end
end


function ApplyTransformerViolationSettingsToDataEng!(data_eng, Multinode_Inputs; resilience_simulator = false)
    # Note: This function was generated with the assistance of AI.
    
    if !Multinode_Inputs.allow_transformer_power_violation || resilience_simulator  # The outage simulator doesn't allow transformer power violations.
        return
    end

    multiplier = 1 + Multinode_Inputs.transformer_power_variation_allowance_fraction

    for (transformer_name, transformer) in get(data_eng, "transformer", Dict())
        # The transformer code is applied to the transformer first, so that the limit from the transformer code is on the transformer
        PowerModelsDistribution._apply_xfmrcode!(transformer, data_eng)
        if haskey(transformer, "sm_ub") && !ismissing(transformer["sm_ub"])
            transformer["sm_ub"] = transformer["sm_ub"] .* multiplier
        end
    end
end


function ApplyTransformerUpgradeSettingsToDataEng!(data_eng, Multinode_Inputs)
    # Note: This function was generated with the assistance of AI.
    if !Multinode_Inputs.model_transformer_upgrades
        return
    end

    transformer_upgrade_options_each_transformer = CreateDictionaryOfTransformerUpgradeOptions(Multinode_Inputs, data_eng)
    for (transformer_name, transformer) in get(data_eng, "transformer", Dict())
        lowercase_name = lowercase(string(transformer_name))
        if haskey(transformer_upgrade_options_each_transformer, lowercase_name)
            transformer["sm_ub"] = maximum(transformer_upgrade_options_each_transformer[lowercase_name]["max_power_kva"])
        end
    end
end


function RemoveCurrentLimitsFromUpgradableLines!(data_eng, Multinode_Inputs)
    # Note: This function was generated with the assistance of AI.
    if !Multinode_Inputs.model_line_upgrades
        return
    end

    for line in create_list_of_upgradable_lines(Multinode_Inputs)
        if !haskey(get(data_eng, "line", Dict()), line)
            continue # The line name is checked in RunDataChecks
        end
        line_data = data_eng["line"][line]
        # The linecode is applied to the line first, and then removed from it, because PMD would otherwise copy the cm_ub from the linecode back to the line when creating the math model
        existing_amps = ExistingLineAmps(line_data, data_eng)
        delete!(line_data, "linecode")
        delete!(line_data, "cm_ub")
        if !isfinite(existing_amps)
            continue # The existing line does not have a rating, which is checked in RunDataChecks
        end
        line_data["existing_current_rating_amps"] = existing_amps
        option_amps = [existing_amps]
        for option in values(Multinode_Inputs.line_upgrade_options)
            if line in lowercase.(string.(option["locations"]))
                push!(option_amps, option["max_amps"])
            end
        end
        line_data["cm_ub"] = fill(Float64(maximum(option_amps)), length(line_data["f_connections"]))
    end
end


function ExistingLineAmpsFromDataEng(data_eng, Multinode_Inputs)
    # Returns a dictionary of the existing current rating (amps) for each upgradable line, which was saved in data_eng by RemoveCurrentLimitsFromUpgradableLines!
    existing_line_amps = Dict{String, Float64}()
    for line in create_list_of_upgradable_lines(Multinode_Inputs)
        if !haskey(get(data_eng, "line", Dict()), line) || !haskey(data_eng["line"][line], "existing_current_rating_amps")
            throw(@error("The existing current rating of the line \"$(line)\" was not found in the PMD model, so the line can't be upgraded. Please check that the line is in the dss file and has a current rating (emergamps)."))
        end
        existing_line_amps[line] = data_eng["line"][line]["existing_current_rating_amps"]
    end
    return existing_line_amps
end


function Create_PMD_Model_For_REopt_Integration(Multinode_Inputs, PMD_number_of_timesteps, time_results; combined_REopt_inputs = "", resilience_simulator = false, BAU_case = false)
    
    if typeof(Multinode_Inputs.PMD_network_input) == String 
        print("\n Parsing the network input file \n")
        data_eng = PowerModelsDistribution.parse_file(Multinode_Inputs.PMD_network_input) #, transformations=[PowerModelsDistribution.remove_all_bounds!])
        @info "Completed parsing the .dss file"
    elseif Multinode_Inputs.PMD_network_input isa AbstractDict
        print("\n Saving the already-parsed PMD network input as a variable")
        data_eng = deepcopy(Multinode_Inputs.PMD_network_input) # A copy is used because the data_eng dictionary is modified below, and this function is called multiple times (such as for each outage simulation)
        print("\n Completed saving the PMD network input as a variable")
    else
        throw(@error("The PMD_network_input input format is not valid"))
    end 

    PowerModelsDistribution.remove_all_bounds!(data_eng; exclude = ["cm_ub","sm_ub","energy_ub"]) # Note: voltage bounds are manually applied later
    RemoveCurrentLimitsFromUpgradableLines!(data_eng, Multinode_Inputs)
    ApplyLineFlowViolationSettingsToDataEng!(data_eng, Multinode_Inputs; resilience_simulator = resilience_simulator)
    ApplyTransformerViolationSettingsToDataEng!(data_eng, Multinode_Inputs; resilience_simulator = resilience_simulator)
    ApplyTransformerUpgradeSettingsToDataEng!(data_eng, Multinode_Inputs)

    data_eng_keys = keys(data_eng)
    print("\n The data_eng keys are $(data_eng_keys)")
    #print("\n The data_eng bus keys are $(keys(data_eng["bus"]))")
    #print("\n The data_eng load keys are $(keys(data_eng["load"]))")

    Start_generate_REopt_nodes_list = now()
    REopt_nodes = REopt.GenerateREoptNodesList(Multinode_Inputs) # Generate a list of the REopt nodes
    
    Start_apply_data_eng_settings = now()
    ApplyDataEngSettings(data_eng, Multinode_Inputs)
    
    Start_apply_load_profile_to_PMD_model = now()
    ApplyLoadProfileToPMDModel(Multinode_Inputs, data_eng, PMD_number_of_timesteps, REopt_nodes; combined_REopt_inputs = combined_REopt_inputs)
    
    Start_create_PMD_generators = now()
    CreatePMDGenerators(Multinode_Inputs, data_eng, REopt_nodes; combined_REopt_inputs = combined_REopt_inputs)

    # Beginning of code provided by AI
        # Kron reduction requires f_connections == t_connections for every line and switch.
        # Some DSS lines include the neutral conductor (4) in connections but reference a
        # 3×3 linecode (so rs is not inlined), or have asymmetric Bus1/Bus2 conductor lists.
        # This function makes both connection vectors consistent before transform_data_model.
        function fix_line_connections_for_kron!(data_eng)
            n_fixed = 0
            for comp_type in ("line", "switch")
                for (name, comp) in get(data_eng, comp_type, Dict())
                    f_conns = get(comp, "f_connections", Int[])
                    t_conns = get(comp, "t_connections", Int[])

                    # Step 1: if an inline rs matrix is smaller than the connection count,
                    # strip conductor 4 (neutral) from both sides.
                    rs = get(comp, "rs", nothing)
                    if rs !== nothing
                        n_matrix = size(rs, 1)
                        if n_matrix < max(length(f_conns), length(t_conns))
                            f_conns = filter(c -> c != 4, f_conns)
                            t_conns = filter(c -> c != 4, t_conns)
                            comp["f_connections"] = f_conns
                            comp["t_connections"] = t_conns
                            n_fixed += 1
                        end
                    end

                    # Step 2: Kron reduction asserts f_connections == t_connections.
                    # If they still differ (e.g. neutral on one end only, or different
                    # ordering from the DSS Bus1/Bus2 specs), force t to match f.
                    if f_conns != t_conns
                        comp["t_connections"] = copy(f_conns)
                        n_fixed += 1
                    end
                end
            end
            println("fix_line_connections_for_kron!: corrected $n_fixed line/switch connection vector(s)")
        end
        fix_line_connections_for_kron!(data_eng)
    # End of code provided by AI

    kron_reduce_indicator=true
    Start_transform_to_math_model = now()
    data_math_mn = PowerModelsDistribution.transform_data_model(data_eng, kron_reduce=kron_reduce_indicator, multinetwork=true) # Transforming the engineering model to a mathematical model in PMD 
    
    # Initialize voltage variable values:
    @info "running add_start_vrvi (this may take a few minutes for large models)\n"
    Start_vrvi = now()
    if Multinode_Inputs.number_of_phases == 1
        PowerModelsDistribution.add_start_vrvi!(data_math_mn)
    else
        @warn "Not using the add_start_vrvi function from PMD because the system is multiphase and the add_start_vrvi function appears not to work with multi-phase systems in this code"
    end

    milliseconds, PMD_vrvi_time_minutes = CalculateComputationTime(Start_vrvi)
    print("\n The PMD_vrvi_time was: $(PMD_vrvi_time_minutes) minutes \n")

    print("\n Instantiating the PMD model (this may take a few minutes for large models)\n")
    Start_instantiate = now()

    if Multinode_Inputs.model_subtype == "LPUBFDiagPowerModel"
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.LPUBFDiagPowerModel, PowerModelsDistribution.build_mn_mc_opf) # Note: instantiate_mc_model automatically converts the "engineering" model into a "mathematical" model
    elseif Multinode_Inputs.model_subtype == "NFAUPowerModel"
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.NFAUPowerModel, PowerModelsDistribution.build_mn_mc_opf)
    elseif Multinode_Inputs.model_subtype == "ACPUPowerModel"
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.ACPUPowerModel, PowerModelsDistribution.build_mn_mc_opf)
    elseif Multinode_Inputs.model_subtype == "ACRUPowerModel"
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.ACRUPowerModel, PowerModelsDistribution.build_mn_mc_opf)
    elseif Multinode_Inputs.model_subtype == "IVRUPowerModel"
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.IVRUPowerModel, PowerModelsDistribution.build_mn_mc_opf)
    elseif Multinode_Inputs.model_subtype == "SOCNLPUBFPowerModel"                                      
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.SOCNLPUBFPowerModel, PowerModelsDistribution.build_mn_mc_opf)
    elseif Multinode_Inputs.model_subtype == "SOCConicUBFPowerModel"
        pm = PowerModelsDistribution.instantiate_mc_model(data_math_mn, PowerModelsDistribution.SOCConicUBFPowerModel, PowerModelsDistribution.build_mn_mc_opf)
    else
        throw(@error("The PMD subtype is not valid"))
    end
    
    milliseconds, PMD_instantiate_time_minutes = CalculateComputationTime(Start_instantiate)
    print("\n The PMD_instantiate_time was: $(PMD_instantiate_time_minutes) minutes \n")
    
    # Record additional computation times for non-outage-simulator models
    if resilience_simulator == false 
        if BAU_case == true
            BAU_indicator = "BAU_model_"
        else
            BAU_indicator = ""
        end

        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"PMD_instantiate_time_minutes"] = PMD_instantiate_time_minutes

        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"PMD_vrvi_time_minutes"] = PMD_vrvi_time_minutes

        milliseconds, PMD_transform_to_math_model_time_minutes = CalculateComputationTime(Start_transform_to_math_model)
        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"PMD_transform_to_math_model_minutes"] = PMD_transform_to_math_model_time_minutes

        milliseconds, generate_REopt_nodes_list_minutes = CalculateComputationTime(Start_generate_REopt_nodes_list)
        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"generate_REopt_nodes_list_minutes"] = generate_REopt_nodes_list_minutes

        milliseconds, apply_data_eng_settings_minutes = CalculateComputationTime(Start_apply_data_eng_settings)
        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"apply_data_eng_settings_minutes"] = apply_data_eng_settings_minutes

        milliseconds, apply_load_profile_to_PMD_model_minutes = CalculateComputationTime(Start_apply_load_profile_to_PMD_model)
        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"apply_load_profile_to_PMD_model_minutes"] = apply_load_profile_to_PMD_model_minutes

        milliseconds, create_PMD_generators_minutes = CalculateComputationTime(Start_create_PMD_generators)
        time_results["Step $(length(keys(time_results))+1): "*BAU_indicator*"create_PMD_generators_minutes"] = create_PMD_generators_minutes
    end

    return pm, data_math_mn, data_eng
end


function TotalGridPurchaseAtNode(m, node, time_step)
    # This function was generated with the assistance of AI.
    # The non-facility-meter nodes are not indexed by energy tier because tiered energy rates are only supported currently at the facility meter node
    grid_purchase = m[Symbol("dvGridPurchase_"*string(node))]
    if ndims(grid_purchase) == 1
        return grid_purchase[time_step]
    else
        return sum(grid_purchase[time_step, tier] for tier in axes(grid_purchase, 2))
    end
end


function CreateREoptTotalExportVariables(m, REoptInputs_Combined)
    # Create Total Export variables for each REopt node, except for the facility meter node

    for p in REoptInputs_Combined
        _n = string("_", p.s.site.node)
        if string(p.s.site.node) != p.s.settings.facilitymeter_node
            m[Symbol("TotalExport"*_n)] = @expression(m, [ts in p.time_steps],
                sum(
                    m[Symbol("dvProductionToGrid"*_n)][t,u,ts] 
                    for t in p.techs.elec, u in p.export_bins_by_tech[t]
                )
                + sum(m[Symbol("dvStorageToGrid"*_n)][b,u,ts] for b in p.s.storage.types.elec, u in p.export_bins_by_storage[b]; init=0.0) # This line includes battery export in the total export
            )
        else
            print("\n Not creating a total export variable for node $(p.s.site.node) because this node is the facility meter node.")
        end
    end

end


function create_load_phase_dictionary(Multinode_Inputs, REopt_nodes, REopt_inputs_combined)
    # Create a dictionary that lists the phases that are associated with each load
    load_phase_dictionary = Dict()

    for p in REopt_inputs_combined
        if p.s.site.node in REopt_nodes
            load_phase_dictionary[p.s.site.node] = p.s.settings.phase_numbers
        end
    end
    return load_phase_dictionary
end


function create_dictionary_for_gen_ind_e_to_REopt_node(Multinode_Inputs, REopt_nodes, load_phase_dictionary, gen_name2ind)

    if Multinode_Inputs.number_of_phases == 1
        gen_ind_e_to_REopt_node = Dict()
        for e in REopt_nodes
            gen_ind_e_temp = gen_name2ind["REopt_gen_$(e)"]
            gen_ind_e_to_REopt_node[gen_ind_e_temp] = e
        end

    elseif Multinode_Inputs.number_of_phases in [2,3]
        gen_ind_e_to_REopt_node = Dict()
        for e in REopt_nodes
            for phase in load_phase_dictionary[e]
                gen_ind_e_temp = gen_name2ind["REopt_gen_node$(e)_phase$(phase)"]
                gen_ind_e_to_REopt_node[gen_ind_e_temp] = e
            end
        end
        
    else
        throw(@error("The number of phases input is not valid"))
    end

    return gen_ind_e_to_REopt_node
end


function generate_PMD_information(Multinode_Inputs, REopt_nodes, REopt_inputs_combined, data_math_mn)
    
    gen_name2ind = Dict(gen["name"] => gen["index"] for (_,gen) in data_math_mn["nw"]["1"]["gen"])

    load_phase_dictionary = create_load_phase_dictionary(Multinode_Inputs, REopt_nodes, REopt_inputs_combined)
    
    gen_ind_e_to_REopt_node = create_dictionary_for_gen_ind_e_to_REopt_node(Multinode_Inputs, REopt_nodes, load_phase_dictionary, gen_name2ind)

    return gen_name2ind, load_phase_dictionary, gen_ind_e_to_REopt_node
end

    
function PhaseBalancingApproachForNode(Multinode_Inputs, p)
    # This function was generated with the assistance of AI.
    # Returns "balanced" or "unbalanced" for a REopt node, based on the phase_balancing_approach_for_multiphase_node_export setting of the node. 
    # A node with one phase (or a model with one phase) has only one phase to supply, so it is "balanced"
    approach = p.s.settings.phase_balancing_approach_for_multiphase_node_export
    if !(approach in ["balanced", "unbalanced"])
        throw(@error("The phase_balancing_approach_for_multiphase_node_export for node $(p.s.site.node), \"$(approach)\", is invalid. The options available in the multinode model are \"balanced\" and \"unbalanced\"."))
    end
    if approach == "unbalanced" && !(Multinode_Inputs.number_of_phases > 1 && length(p.s.settings.phase_numbers) > 1)
        return "balanced"
    end
    return approach
end


function CreateUnbalancedPhasePowerForNodes(m, Multinode_Inputs, REopt_inputs_combined, REopt_nodes, time_steps)
    # Note: this function was generated with the assistance of AI.
    # For each REopt node that uses the "unbalanced" phase_balancing_approach_for_multiphase_node_export, allocate the power of the node's technologies and batteries to the phases of the node. Positive is power exported into the network.

    node_phase_power = Dict{String, Any}()

    for p in REopt_inputs_combined
        node = p.s.site.node
        if !(string(node) in string.(REopt_nodes)) || (PhaseBalancingApproachForNode(Multinode_Inputs, p) != "unbalanced")
            continue
        end

        _n = string("_", node)
        node_phases = collect(p.s.settings.phase_numbers)
        number_of_node_phases = length(node_phases)
        steps = collect(intersect(time_steps, p.time_steps))
        techs = p.techs.elec
        batteries = p.s.storage.types.elec

        production_on_phase = "dvProductionOnPhase"*_n
        discharge_on_phase = "dvDischargeOnPhase"*_n
        charge_on_phase = "dvChargeOnPhase"*_n
        m[Symbol(production_on_phase)] = @variable(m, [t in techs, ph in node_phases, ts in steps], base_name=production_on_phase, lower_bound=0)
        m[Symbol(discharge_on_phase)] = @variable(m, [b in batteries, ph in node_phases, ts in steps], base_name=discharge_on_phase, lower_bound=0)
        m[Symbol(charge_on_phase)] = @variable(m, [b in batteries, ph in node_phases, ts in steps], base_name=charge_on_phase, lower_bound=0)

        # The production on the phases adds up to the production of each technology that is not curtailed
        @constraint(m, [t in techs, ts in steps],
            sum(m[Symbol(production_on_phase)][t, ph, ts] for ph in node_phases) ==
            (p.production_factor[t, ts] * p.levelization_factor[t] * m[Symbol("dvRatedProduction"*_n)][t, ts]) - m[Symbol("dvCurtail"*_n)][t, ts]
        )

        # The discharge on the phases adds up to the total discharge of each battery
        @constraint(m, [b in batteries, ts in steps],
            sum(m[Symbol(discharge_on_phase)][b, ph, ts] for ph in node_phases) == m[Symbol("dvDischargeFromStorage"*_n)][b, ts]
        )

        # The charge on the phases adds up to the total charge of each battery (the charge from the node's technologies and from the grid)
        @constraint(m, [b in batteries, ts in steps],
            sum(m[Symbol(charge_on_phase)][b, ph, ts] for ph in node_phases) ==
            sum(m[Symbol("dvProductionToStorage"*_n)][b, t, ts] for t in techs) + m[Symbol("dvGridToStorage"*_n)][b, ts]
        )

        # The power from the technologies and batteries on each phase (positive is power into the network)
        technology_and_battery_power = @expression(m, [ph in node_phases, ts in steps],
            sum(m[Symbol(production_on_phase)][t, ph, ts] for t in techs) +
            sum(m[Symbol(discharge_on_phase)][b, ph, ts] - m[Symbol(charge_on_phase)][b, ph, ts] for b in batteries)
        )

        # The net power on each phase: an even split of the node's net power, adjusted by how the technologies and batteries differ from an even split
        node_phase_power[string(node)] = @expression(m, [ph in node_phases, ts in steps],
            (m[Symbol("TotalExport"*_n)][ts] - TotalGridPurchaseAtNode(m, node, ts)) / number_of_node_phases +
            technology_and_battery_power[ph, ts] - sum(technology_and_battery_power[ph2, ts] for ph2 in node_phases) / number_of_node_phases
        )
        m[Symbol("PowerOnEachPhase"*_n)] = node_phase_power[string(node)]
    end

    return node_phase_power
end


function LinkREoptAndPMD(pm, m, data_math_mn, Multinode_Inputs, REopt_nodes, REopt_inputs_combined; gen_name2ind=nothing, load_phase_dictionary=nothing, gen_ind_e_to_REopt_node=nothing, node_phase_power=Dict{String, Any}())
    # Link the PMD and REopt variables through constraints
    
    if gen_name2ind === nothing || load_phase_dictionary === nothing || gen_ind_e_to_REopt_node === nothing
        gen_name2ind, load_phase_dictionary, gen_ind_e_to_REopt_node = generate_PMD_information(Multinode_Inputs, REopt_nodes, REopt_inputs_combined, data_math_mn)
    end
    
    if Multinode_Inputs.display_information_during_modeling_run
        print("\n gen_ind_e_to_REopt_node")
        print(gen_ind_e_to_REopt_node)
        print("\n")
    end

    REopt_gen_ind_e = ""
    phase_of_generator = Dict{Int, Int}() # The phase that each PMD generator is for (used for the multiphase nodes)

    if Multinode_Inputs.number_of_phases == 1
        REopt_gen_ind_e = [gen_name2ind["REopt_gen_$(e)"] for e in REopt_nodes];

    elseif (Multinode_Inputs.number_of_phases == 2) || (Multinode_Inputs.number_of_phases == 3)

        REopt_gen_ind_e = []
        
        if Multinode_Inputs.display_information_during_modeling_run
            print("\n Gen name to index: ")
            print(gen_name2ind)
        end

        for e in REopt_nodes
            for phase in load_phase_dictionary[e]
                # Add the gen index to the REopt_gen_ind_e list
                gen_ind_e_temp = gen_name2ind["REopt_gen_node$(e)_phase$(phase)"]
                push!(REopt_gen_ind_e, gen_ind_e_temp)
                phase_of_generator[gen_ind_e_temp] = phase

            end
        end
    else
        throw(@error("Error in the number of phases"))
    end
    
    PMDTimeSteps_InREoptTimes = Multinode_Inputs.PMD_time_steps
    PMDTimeSteps_Indeces = collect(1:length(PMDTimeSteps_InREoptTimes))
    
    p_for_node = Dict(string(p.s.site.node) => p for p in REopt_inputs_combined)

    for e in REopt_gen_ind_e  #Note: the REopt_gen_ind_e does not contain the facility meter
        
        node = gen_ind_e_to_REopt_node[e]
        number_of_phases_at_load = length(load_phase_dictionary[node])
        phase_balancing_approach = PhaseBalancingApproachForNode(Multinode_Inputs, p_for_node[string(node)])
         
        if phase_balancing_approach == "balanced"
            # Note: evenly split the total export and import across each phase associated with that load (aka REopt node, aka PMD generator)
            JuMP.@constraint(m, [k in PMDTimeSteps_Indeces],  
                                PowerModelsDistribution.var(pm, k, :pg, e).data[1] .== round((1/number_of_phases_at_load), digits = 6) * (m[Symbol("TotalExport_"*string(node))][PMDTimeSteps_InREoptTimes[k]] - TotalGridPurchaseAtNode(m, node, PMDTimeSteps_InREoptTimes[k]))   # negative power "generation" is a load
            )
        else
            # "unbalanced": the power of the PMD generator for this phase is the net power that the node's technologies and batteries allocate to the phase (see CreateUnbalancedPhasePowerForNodes). 
            # Note: each PMD generator has one conductor (the neutral is removed), so the generator's variable (.data[1]) is for the generator's own phase
            if !haskey(node_phase_power, string(node))
                throw(@error("The node_phase_power was not created for node $(node), which uses the unbalanced phase_balancing_approach_for_multiphase_node_export"))
            end
            JuMP.@constraint(m, [k in PMDTimeSteps_Indeces],  
                                PowerModelsDistribution.var(pm, k, :pg, e).data[1] .== node_phase_power[string(node)][phase_of_generator[e], PMDTimeSteps_InREoptTimes[k]]
            )
        end

        # TODO: add reactive power to the REopt nodes
        if Multinode_Inputs.model_subtype != "NFAUPowerModel"
            JuMP.@constraint(m, [k in PMDTimeSteps_Indeces],
                                PowerModelsDistribution.var(pm, k, :qg, e).data[1] .== 0.0 # m[:dvFreeReactivePower][e,k]  # (1/number_of_phases_at_load) * m[Symbol("TotalExport_"*string(buses[e]))][PMDTimeSteps_InREoptTimes[k]] - m[Symbol("dvGridPurchase_"*string(buses[e]))][PMDTimeSteps_InREoptTimes[k]] 
            )
        end

    end

    return REopt_gen_ind_e, load_phase_dictionary, gen_ind_e_to_REopt_node

end


function add_transformer_lines_to_the_dictionary(data_eng, lines, phases_for_each_line)
    # Represent transformers as lines because voltage is not modeled in the simple power balance representation without PMD

    transformers = collect(keys(get(data_eng, "transformer", Dict()))) # The network might not have any transformers
    transformer_busses = Dict()
    for transformer_name in transformers
        transformer_bus1 = data_eng["transformer"][transformer_name]["bus"][1]
        transformer_bus2 = data_eng["transformer"][transformer_name]["bus"][2]
        transformer_line = "xfmr_line_"*string(transformer_bus1)*"_"*string(transformer_bus2) 
        transformer_busses[transformer_line] = [transformer_bus1, transformer_bus2]
        if !(transformer_line in lines)     
            push!(lines, transformer_line)
        else
            print("\n Not adding $(transformer_line) to the lines vector because it already exists. This is likely due to a multiple single phase transformers (or voltage regulators) connecting the same busses. The total power rating for these may need to be added together in the model inputs.")
        end

        # Remove the 4 connection (the neutral I think) for the purposes of this simple power balance equation. Note: filter (not filter!) is used so that the transformer connections in data_eng are not modified
        transformer_phases = filter(x -> x != 4, data_eng["transformer"][transformer_name]["connections"][1])

        # Add the phases for the transformer line to dictionary:
        if !(transformer_line in collect(keys(phases_for_each_line)))  # use this conditional to avoid adding multiple lines for the same connection between two nodes (could occur if there are single phase transformers or voltage regulators connecting each of of two adjacent three-phase busses)
            phases_for_each_line[transformer_line] = transformer_phases
        else
            # Add the phase to the existing line between the two busses (which is from another transformer or voltage regulator, likely a single phase transformer connecting the same two busses)
            phases_for_each_line[transformer_line] = unique(vcat(phases_for_each_line[transformer_line], transformer_phases))
        end
    end

    return phases_for_each_line, lines, transformer_busses
end


function CreateDictionaryOfNodeConnections(Multinode_Inputs, data_eng)
   # Create dictionary with information about which lines are connected to each bus

    summed_lengths_to_sourcebus_dict, lengths_to_sourcebus_dict, line_names_to_sourcebus_dict, paths, neighbors = REopt.DetermineDistanceFromSourcebus(Multinode_Inputs, data_eng)
    print("\n Finished determining the distance from the sourcebus")

    # Create a new dictionary based on the paths (which will include the transformer path)
    line_names_to_sourcebus_dict_including_transformers = "This variable is not used anymore" # Dict()

    # Initial the lines vector based on data in PMD (which doesn't represent the transformers as lines)
    lines = collect(keys(data_eng["line"]))

    # Initiate this dictionary with just the phases for each line; 
    phases_for_each_line =  create_dictionary_of_phases_for_each_line(data_eng) 
    
    # Then add the line IDs and phases for each transformer, representing the transformers as lines
    phases_for_each_line_and_transformer_line, lines, transformer_busses = add_transformer_lines_to_the_dictionary(data_eng, lines, phases_for_each_line)

    connections_upstream_busses = Dict()
    connections_downstream_busses = Dict()
    all_lines_including_transformers_converted_to_lines = collect(keys(phases_for_each_line_and_transformer_line))

    all_busses = keys(neighbors)
    for bus in all_busses
        upstream_path = paths[bus]
        neighboring_busses = neighbors[bus]

        overlap = intersect(neighboring_busses, upstream_path)
        if length(overlap) > 1 # This should be correected if want to model mesh networks
            throw(@error("There are multiple upstream busses to bus $(bus)"))
        end

        if length(overlap) == 1
            #print("\n Overlap length is 1")
            upstream_bus = overlap[1]
        else
            print("\n Overlap length is not 1 or greater than 1 for bus $(bus), which should be the source bus")
            print("\n")
            upstream_bus = "N/A"
        end

        downstream_busses = setdiff(neighboring_busses, upstream_path) # Finds the busses that are neighbors that are not part of the upstream path
        connections_upstream_busses[bus] = upstream_bus
        connections_downstream_busses[bus] = downstream_busses
    end
   
    bus_pair_to_line_conversion = Dict()

    for line in all_lines_including_transformers_converted_to_lines
        if line in keys(data_eng["line"])
            node1 = data_eng["line"][line]["f_bus"]
            node2 = data_eng["line"][line]["t_bus"]
            bus_pair_to_line_conversion[(node1, node2)] = line
        elseif line in keys(transformer_busses)
            node1 = transformer_busses[line][1]
            node2 = transformer_busses[line][2]
            bus_pair_to_line_conversion[(node1, node2)] = line
        else
            throw(@error("Error converting the bus-pair to line for line $(line) "))
        end
    end

    connections_upstream_lines = Dict()
    connections_downstream_lines = Dict()

    # Loop through all downstream connections_busses and identify the corresponding line using the bus_pair_to_line_conversion
    for bus in collect(keys(connections_downstream_busses))
        downstream_lines_temp = []       
        downstream_buses = connections_downstream_busses[bus]
        for downstream_bus in downstream_buses
            if (bus, downstream_bus) in keys(bus_pair_to_line_conversion)
                push!(downstream_lines_temp, bus_pair_to_line_conversion[(bus, downstream_bus)])
            elseif (downstream_bus, bus) in keys(bus_pair_to_line_conversion)
                push!(downstream_lines_temp, bus_pair_to_line_conversion[(downstream_bus, bus)])
            else
                throw(@error("No line found for the downstream neighboring bus pair $(bus) and $(downstream_bus)"))
            end
        end
        connections_downstream_lines[bus] = downstream_lines_temp
    end

    # Loop through all upstream connections_busses and identify the corresponding line using the bus_pair_to_line_conversion
    for bus in collect(keys(connections_upstream_busses))
        upstream_lines_temp = []       
        upstream_bus = connections_upstream_busses[bus]
        #for upstream_bus in upstream_buses # use something like this for mesh networks probably
        if (bus, upstream_bus) in keys(bus_pair_to_line_conversion)
            push!(upstream_lines_temp, bus_pair_to_line_conversion[(bus, upstream_bus)])
        elseif (upstream_bus, bus) in keys(bus_pair_to_line_conversion)
            push!(upstream_lines_temp, bus_pair_to_line_conversion[(upstream_bus, bus)])
        elseif bus == Multinode_Inputs.substation_node
            print("\n The bus $(bus) is the substation node, so no upstream lines are being added to the connections_upstream_lines dictionary for that bus")
        else
            throw(@error("No line found for the upstream neighboring bus pair $(bus) and $(upstream_bus)"))
        end
        #end
        connections_upstream_lines[bus] = upstream_lines_temp
    end

    #Start of code segment created by AI
    # --- Repair phantom-edge orientation -------------------------------------
    # The phase-agnostic BFS in DeterminePathToSourcebus can classify some real
    # tree edges as non-tree (because the union graph over all phases has
    # shortcuts that don't exist on any individual phase). Such lines end up in
    # both endpoints' downstream lists and zero upstream lists, which makes
    # their dvPline a free degree of freedom and breaks power balance on
    # simple power balance timesteps. Re-orient each such line so it appears in exactly
    # one bus's upstream list and one bus's downstream list (closer-to-source
    # bus becomes the "from" end).
    for ln in all_lines_including_transformers_converted_to_lines
        in_up = [b for (b, lns) in connections_upstream_lines   if ln in lns]
        in_dn = [b for (b, lns) in connections_downstream_lines if ln in lns]
        if length(in_up) == 0 && length(in_dn) == 2
            bus_a, bus_b = in_dn
            d_a = get(summed_lengths_to_sourcebus_dict, bus_a, Inf)
            d_b = get(summed_lengths_to_sourcebus_dict, bus_b, Inf)
            from_bus, to_bus = d_a <= d_b ? (bus_a, bus_b) : (bus_b, bus_a)
            filter!(x -> x != ln, connections_downstream_lines[to_bus])
            push!(get!(connections_upstream_lines, to_bus, []), ln)
            @info "Phantom-edge repair: line $ln re-oriented as $from_bus -> $to_bus"
        end
    end
    # --------------------------------------------------------------------------
    # End of code segment created by AI

    all_connections_lines_to_busses = merge(connections_downstream_lines, connections_upstream_lines) do a, b
                                            vcat(a, b)
                                        end

    return all_connections_lines_to_busses, 
           connections_upstream_lines, 
           connections_downstream_lines, 
           lines, 
           transformer_busses, 
           line_names_to_sourcebus_dict_including_transformers, 
           phases_for_each_line_and_transformer_line,
           paths,
           neighbors,
           connections_upstream_busses,
           connections_downstream_busses,
           bus_pair_to_line_conversion
end


function create_dictionary_of_phases_for_each_line(data_eng)
    data = Dict([])

    for line in keys(data_eng["line"])
        data[line] = filter(x -> x != 4, data_eng["line"][line]["t_connections"]) # remove the 4 (the neutral) to get the phase numbers, as is done for the busses and transformers. A new array is created so that data_eng is not modified
    end
    
    return data
end


function create_dictionary_of_phases_for_each_bus(data_eng)
    data = Dict([])

    for bus in keys(data_eng["bus"])
        data[bus] = filter(x -> x != 4, data_eng["bus"][bus]["terminals"])  # remove the 4 from the list of terminals to get the phase numbers
    end

    return data
end


function CheckTransformerUpgradeOptions(Multinode_Inputs, data_eng)
    # Note: This function was generated with the assistance of AI.
    # Checks the transformer upgrade options before the optimization is run. Each option needs the keys "transformers", "max_power_kva", "number_of_phases", and "cost_per_transformer". Each transformer that is listed 
    # must be a transformer in the dss file (the names are not case sensitive), must have a rating (kVA) in the dss file, and must have the number of phases that is defined for the option.
    if isempty(Multinode_Inputs.transformer_upgrade_options)
        @warn "model_transformer_upgrades is true, but the transformer_upgrade_options are empty, so there are no transformers that can be upgraded."
        return
    end

    transformers_in_data_eng = Dict(lowercase(string(name)) => transformer for (name, transformer) in get(data_eng, "transformer", Dict()))

    for (option_name, option) in Multinode_Inputs.transformer_upgrade_options
        for key in ["transformers", "max_power_kva", "number_of_phases", "cost_per_transformer"]
            if !haskey(option, key)
                throw(@error("The transformer upgrade option \"$(option_name)\" does not have the key \"$(key)\". Each transformer upgrade option needs the keys \"transformers\", \"max_power_kva\", \"number_of_phases\", and \"cost_per_transformer\"."))
            end
        end
        if !(option["max_power_kva"] isa Real) || option["max_power_kva"] <= 0
            throw(@error("The max_power_kva of the transformer upgrade option \"$(option_name)\" must be a number greater than zero."))
        end
        if !(option["cost_per_transformer"] isa Real) || option["cost_per_transformer"] < 0
            throw(@error("The cost_per_transformer of the transformer upgrade option \"$(option_name)\" must be a number that is not negative."))
        end
        if !(option["number_of_phases"] in [1, 2, 3])
            throw(@error("The number_of_phases of the transformer upgrade option \"$(option_name)\" must be 1, 2, or 3."))
        end
        if isempty(option["transformers"])
            throw(@error("The transformer upgrade option \"$(option_name)\" does not list any transformers."))
        end

        for transformer_name in option["transformers"]
            lowercase_name = lowercase(string(transformer_name))
            if !haskey(transformers_in_data_eng, lowercase_name)
                throw(@error("The transformer \"$(transformer_name)\" in the transformer upgrade option \"$(option_name)\" is not a transformer in the PMD network. The transformers in the network are: $(sort(collect(keys(transformers_in_data_eng))))"))
            end
            transformer = transformers_in_data_eng[lowercase_name]
            if !isfinite(ExistingTransformerKva(transformer, data_eng))
                throw(@error("The transformer \"$(transformer_name)\" does not have a rating (kva) in the dss file, so it can't be upgraded. Please define the kva of the transformer in the dss file."))
            end
            number_of_phases_of_transformer = length(filter(x -> x != 4, transformer["connections"][1]))
            if number_of_phases_of_transformer != option["number_of_phases"]
                throw(@error("The transformer upgrade option \"$(option_name)\" has number_of_phases = $(option["number_of_phases"]), but the transformer \"$(transformer_name)\" has $(number_of_phases_of_transformer) phase(s) in the dss file."))
            end
        end
    end
end


function BusNameMismatchMessage(node, bus_names)
    # This function was generated with the assistance of AI.
    # Generates an error message for a REopt node that is not a bus in the PMD network. Bus names are case sensitive, and are converted to lowercase when a .dss file is parsed
    case_insensitive_matches = filter(bus -> lowercase(bus) == lowercase(string(node)), string.(bus_names))
    message = "The REopt node $(node) is not a bus in the PMD network."
    if !isempty(case_insensitive_matches)
        message *= " A bus named $(case_insensitive_matches) was found, so the node needs to be entered with the same capitalization as the bus name. Note that bus names are converted to lowercase when a .dss file is parsed."
    else
        message *= " The busses in the PMD network are: $(sort(string.(bus_names)))"
    end
    return message
end


function CheckThatREoptNodesAreBusses(Multinode_Inputs, data_eng)
    # This function was generated with the assistance of AI.
    # Check that each REopt node (the facility meter node is not included) is a bus in the PMD network, with the same name
    bus_names = string.(collect(keys(data_eng["bus"])))
    for node in GenerateREoptNodesList(Multinode_Inputs)
        if !(string(node) in bus_names)
            throw(@error(BusNameMismatchMessage(node, bus_names)))
        end
    end
end


function BusPhasesForREoptNode(phases_for_each_bus, node)
    # This function was generated with the assistance of AI.
    # The phases of the bus that is associated with a REopt node
    if !haskey(phases_for_each_bus, string(node))
        throw(@error(BusNameMismatchMessage(node, collect(keys(phases_for_each_bus)))))
    end
    return phases_for_each_bus[string(node)]
end


function TransformerRatingPerPhaseKw(transformer)
    # Note: this function was generated by AI
    # The nominal power rating (sm_nom, in kVA) of the first winding of the transformer, divided evenly across the phases of the transformer (the neutral, terminal 4, is not a phase). 
    # Returns Inf if the transformer does not have a rating
    phases = filter(x -> x != 4, transformer["connections"][1])
    has_rating = haskey(transformer, "sm_nom") && !ismissing(transformer["sm_nom"]) && !isempty(transformer["sm_nom"])
    rating_kva = has_rating ? Float64(first(transformer["sm_nom"])) : Inf
    return rating_kva / length(phases), phases
end


function CreateTransformerPowerLimitsForEachPhase(data_eng; rating_per_phase_kw_override=Dict{String, Any}())
    # Note: this function was generated by AI
    limits = Dict{String, Dict{Int, Any}}()
    for (transformer_name, transformer) in get(data_eng, "transformer", Dict())
        transformer_line = TransformerLineName(transformer)
        rating_per_phase_kw, phases = TransformerRatingPerPhaseKw(transformer)
        rating_per_phase_kw = get(rating_per_phase_kw_override, lowercase(string(transformer_name)), rating_per_phase_kw)
        limits_for_line = get!(limits, transformer_line, Dict{Int, Any}())
        for phase in phases
            previous_limit = get(limits_for_line, phase, 0.0)
            if (previous_limit isa Real && isinf(previous_limit)) || (rating_per_phase_kw isa Real && isinf(rating_per_phase_kw))
                limits_for_line[phase] = Inf
            else
                limits_for_line[phase] = previous_limit + rating_per_phase_kw
            end
        end
    end
    return limits
end


function AddTransformerPowerLimitsToPMDTimesteps(pm, data_eng, data_math_mn; Multinode_Inputs=nothing, allow_violations=false, rating_per_phase_kw_override=Dict{String, Any}())
    # The rating_per_phase_kw_override is a dictionary of ratings (kW for each phase, as a number or a JuMP expression) for transformers (with the lowercase names of the transformers as the keys) that are used
    # instead of the rating in data_eng (this is used for the transformer upgrades).
    # Note: this function was generated with the assistance of AI
    rating_per_phase_kw = Dict{String, Any}()
    transformer_name_of_pmd_transformer = Dict{String, String}() # The name of the transformer in data_eng for each transformer name in the PMD model
    for (transformer_name, transformer) in get(data_eng, "transformer", Dict())
        rating, _ = TransformerRatingPerPhaseKw(transformer)
        rating = get(rating_per_phase_kw_override, lowercase(string(transformer_name)), rating)
        if !(rating isa Real && isinf(rating))
            rating_per_phase_kw[string(transformer_name)] = rating
            transformer_name_of_pmd_transformer[string(transformer_name)] = string(transformer_name)
            for winding in eachindex(transformer["bus"])
                transformer_name_of_pmd_transformer["_virtual_transformer.$(transformer_name).$(winding)"] = string(transformer_name)
            end
        end
    end

    m = pm.model
    sbase = get(data_math_mn["nw"]["1"]["settings"], "sbase", 1.0) # The PMD power variables are in per unit, and the base power is in kW
    number_of_limits = 0
    network_ids = sort(collect(PowerModelsDistribution.nw_ids(pm)))
    transformers_with_cost_added = Set{Tuple{String, Int}}()

    if allow_violations
        allowed_fraction = Multinode_Inputs.transformer_power_variation_allowance_fraction
        transformers_with_violations = sort(collect(keys(rating_per_phase_kw)))
        if !isempty(transformers_with_violations)
            @variable(m, dvTransformerPowerViolationPMD[transformer in transformers_with_violations, nw in network_ids], lower_bound = 0, upper_bound = rating_per_phase_kw[transformer] * allowed_fraction)
            for transformer in transformers_with_violations
                m[:TransformerPowerRatedKw][transformer] = rating_per_phase_kw[transformer]
            end
        end
    end

    for nw in network_ids
        pt = PowerModelsDistribution.var(pm, nw, :pt)
        connections = Dict((l,i,j) => conns for (bus, entry) in PowerModelsDistribution.ref(pm, nw, :bus_arcs_conns_transformer) for ((l,i,j), conns) in entry)

        for (l, transformer) in PowerModelsDistribution.ref(pm, nw, :transformer)
            name = string(get(transformer, "name", ""))
            if !haskey(transformer_name_of_pmd_transformer, name)
                continue # No limit, because the transformer does not have a rating
            end
            transformer_name = transformer_name_of_pmd_transformer[name]
            limit = rating_per_phase_kw[transformer_name] / sbase
            upper_limit = limit
            lower_limit = -limit
            if allow_violations
                violation = m[:dvTransformerPowerViolationPMD][transformer_name, nw] / sbase
                upper_limit = limit + violation
                lower_limit = -limit - violation
                if !((transformer_name, nw) in transformers_with_cost_added) # the windings of a transformer share a violation variable, so its cost is added once
                    add_to_expression!(m[:TransformerPowerViolationCost], Multinode_Inputs.cost_per_transformer_power_violation, m[:dvTransformerPowerViolationPMD][transformer_name, nw])
                    push!(transformers_with_cost_added, (transformer_name, nw))
                end
            end

            for arc in [(l, transformer["f_bus"], transformer["t_bus"]), (l, transformer["t_bus"], transformer["f_bus"])]
                for c in connections[arc]
                    if c == 4
                        continue # the neutral
                    end
                    @constraint(m, pt[arc][c] <= upper_limit)
                    @constraint(m, pt[arc][c] >= lower_limit)
                    number_of_limits += 2
                end
            end
        end
    end

    print("\n Added $(number_of_limits) transformer power limits to the PMD timesteps")
end


function AddZeroPowerForDeenergizedTransformers(Multinode_Inputs, pm, data_eng, deenergized_transformers, REoptTimeSteps; ResilienceSimulator=false, ResilienceEventLength_Timesteps=0)
    # Note: this function was generated with the assistance of AI.
    # Fixes the power through the de-energized transformers (the lowercase names in deenergized_transformers) to zero during the REoptTimeSteps.
    # In the time steps modeled with PMD, the active power of every winding and phase of the transformer is zero (and the reactive power is also zero for single-phase systems). 
    # In the time steps modeled with the simple power balance model, the flow of each phase of the line that represents the transformer is zero.
    m = pm.model
    transformers = Dict(lowercase(string(name)) => transformer for (name, transformer) in get(data_eng, "transformer", Dict()))

    # The time steps that PMD is applied to (in the resilience simulator, the time steps are 1 to the length of the resilience event)
    if ResilienceSimulator == false
        PMDTimeSteps_InREoptTimes = Multinode_Inputs.PMD_time_steps
        time_steps_without_PMD = Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD ? setdiff(collect(1:Int(8760 * Multinode_Inputs.time_steps_per_hour)), PMDTimeSteps_InREoptTimes) : Int[]
    else
        PMDTimeSteps_InREoptTimes = collect(1:ResilienceEventLength_Timesteps)
        time_steps_without_PMD = Int[]
    end

    # The name of the de-energized transformer for each name in the PMD model (PMD splits each transformer into virtual transformers for the windings)
    transformer_name_of_pmd_transformer = Dict{String, String}()
    for name in deenergized_transformers
        transformer_name_of_pmd_transformer[name] = name
        for winding in eachindex(transformers[name]["bus"])
            transformer_name_of_pmd_transformer["_virtual_transformer.$(name).$(winding)"] = name
        end
    end

    # Every de-energized transformer must be in the PMD model
    transformers_found_in_PMD = Set{String}()
    for (l, transformer) in PowerModelsDistribution.ref(pm, 1, :transformer)
        pmd_name = lowercase(string(get(transformer, "name", "")))
        if haskey(transformer_name_of_pmd_transformer, pmd_name)
            push!(transformers_found_in_PMD, transformer_name_of_pmd_transformer[pmd_name])
        end
    end
    transformers_not_found_in_PMD = setdiff(deenergized_transformers, transformers_found_in_PMD)
    if !isempty(transformers_not_found_in_PMD)
        throw(@error("The de-energized transformers $(transformers_not_found_in_PMD) were not found in the PMD model, so the power through them can't be set to zero."))
    end

    for timestep in REoptTimeSteps
        if timestep in PMDTimeSteps_InREoptTimes
            nw = findfirst(==(timestep), PMDTimeSteps_InREoptTimes) # the index of the PMD network for the time step
            pt = PowerModelsDistribution.var(pm, nw, :pt)
            qt = haskey(PowerModelsDistribution.var(pm, nw), :qt) ? PowerModelsDistribution.var(pm, nw, :qt) : nothing
            connections = Dict((l,i,j) => conns for (bus, entry) in PowerModelsDistribution.ref(pm, nw, :bus_arcs_conns_transformer) for ((l,i,j), conns) in entry)

            for (l, transformer) in PowerModelsDistribution.ref(pm, nw, :transformer)
                if !haskey(transformer_name_of_pmd_transformer, lowercase(string(get(transformer, "name", ""))))
                    continue
                end
                for arc in [(l, transformer["f_bus"], transformer["t_bus"]), (l, transformer["t_bus"], transformer["f_bus"])]
                    for c in connections[arc]
                        if c == 4
                            continue # the neutral
                        end
                        @constraint(m, pt[arc][c] == 0)
                        if qt !== nothing && Multinode_Inputs.number_of_phases == 1
                            @constraint(m, qt[arc][c] == 0)
                        end
                    end
                end
            end

        elseif timestep in time_steps_without_PMD
            index = findfirst(==(timestep), time_steps_without_PMD) # the index of the time step in the simple power balance model
            for name in deenergized_transformers
                _, phases = TransformerRatingPerPhaseKw(transformers[name])
                for phase in phases
                    @constraint(m, m[:dvPline][TransformerLineName(transformers[name]), phase, index] == 0)
                end
            end
        end
    end
end


function AddSimplePowerBalanceConstraintsToNonPMDTimesteps(Multinode_Inputs, REoptInputs_Combined, pm, m, REoptTimeSteps, LineInfo, REopt_nodes, data_eng; phases_for_each_line=nothing, phases_for_each_bus=nothing, node_phase_power=Dict{String, Any}())
    print("\n Adding Simple Power Balance Constraints to Non-PMD Timesteps: This can take a few minutes for very large models")
    
    time_steps_without_PMD = setdiff(REoptTimeSteps, Multinode_Inputs.PMD_time_steps)
    indeces = collect(1:length(time_steps_without_PMD))
    print("\n Generated timesteps vector and indeces")

    connections, connections_upstream, connections_downstream, lines, transformer_busses, line_names_to_sourcebus_dict_including_transformers, phases_for_each_line_and_transformer_line, paths, neighbors, connections_upstream_busses, connections_downstream_busses, bus_pair_to_line_conversion = CreateDictionaryOfNodeConnections(Multinode_Inputs, data_eng)  # Note: the lines variable here includes lines that represent the transformer
    print("\n Finished creating a dictionary of node connections")

    if Multinode_Inputs.display_information_during_modeling_run
        print("\n")
        print("\n Connectivity information used in the simple power balance model:")
        print("\n The connections are: ")
        print(connections)
        print("\n\n The upstream connections are: ")
        print(connections_upstream)  
        print("\n\n The downstream connections are: ")
        print(connections_downstream)
        print("\n")
        print("\n")
    end

    if Multinode_Inputs.number_of_phases == 3
        phases = [1,2,3]
    elseif Multinode_Inputs.number_of_phases == 2
        phases = [1,2]
    elseif Multinode_Inputs.number_of_phases == 1
        phases = [1]
    else
        throw(@error("The input for the number of phases is invalid"))
    end
    
    # Create a dictionary such that, for instance, phases_for_each_line["line_name"] = [1,2,3] for three phase, or [3] for single phase on phase #3, or [2,3] for two phase
    print("\n Generating dvP variable for busses (this may take a few minutes for large models using the simple power balance constraints)")
    
    if phases_for_each_bus === nothing
        phases_for_each_bus = create_dictionary_of_phases_for_each_bus(data_eng)
    end
    all_busses = collect(keys(data_eng["bus"])) # This includes both the PMD and the REopt busses
    @variable(m, dvP[bus in all_busses, phase in phases, t in indeces; phase in phases_for_each_bus[bus]] >= -1000000 )
    #@variable(m, Q[REopt_nodes] >= -10000000)
    
    print("\n Generating dvP variable for lines (this may take a few minutes for large models using the simple power balance constraints)")
    if phases_for_each_line === nothing
        phases_for_each_line = create_dictionary_of_phases_for_each_line(data_eng)
    end
    
    if Multinode_Inputs.display_information_during_modeling_run
        print("\n The lines are: $(lines)")
        print("\n")
        print("\n The phases for each line are: $(phases_for_each_line_and_transformer_line)")
        print("\n")
    end
    
    @variable(m, dvPline[line in lines, phase in phases, t in indeces; phase in phases_for_each_line_and_transformer_line[line]] >= -1000000)
    #@variable(m, dvQline[lines, indeces])
    print("\n Completed dvP variable generation")
       
    phases_for_each_line = phases_for_each_line_and_transformer_line

    # The power limit for each phase of the lines that represent transformers, based on the transformer ratings. Phases of transformers without a rating are not limited (the 100000000 kW is a large number that represents no limit)
    # If transformer upgrades are modeled, the limits of the upgradable transformers are JuMP expressions of the rating that is chosen for the transformer (see model_transformer_upgrades)
    transformer_upgrade_ratings = haskey(m, :TransformerUpgradeRatingKwPerPhase) ? m[:TransformerUpgradeRatingKwPerPhase] : Dict{String, Any}()
    transformer_power_limits = CreateTransformerPowerLimitsForEachPhase(data_eng; rating_per_phase_kw_override = transformer_upgrade_ratings)
    function transformer_limit_kw(line, phase)
        limit = get(get(transformer_power_limits, line, Dict{Int,Any}()), phase, Inf)
        return limit isa Real ? min(limit, 100000000.0) : limit
    end

    transformer_line_ratings = Dict{String, Float64}()
    if Multinode_Inputs.allow_transformer_power_violation
        # This if statement was generated with the assistance of AI
        for line in lines
            if line in keys(transformer_busses)
                rating = minimum(transformer_limit_kw(line, phase) for phase in phases_for_each_line[line])
                if rating < 100000000.0
                    transformer_line_ratings[line] = rating
                end
            end
        end
        transformer_lines_with_violations = sort(collect(keys(transformer_line_ratings)))
        if !isempty(transformer_lines_with_violations)
            @variable(m, dvTransformerPowerViolationSimplePowerBalance[line in transformer_lines_with_violations, t in indeces], lower_bound = 0, 
                         upper_bound = transformer_line_ratings[line] * Multinode_Inputs.transformer_power_variation_allowance_fraction)
            for line in transformer_lines_with_violations
                m[:TransformerPowerRatedKw][line] = transformer_line_ratings[line]
            end
        end
    end

    function add_transformer_line_limits(line)
        # This function was generated with the assistance of AI.
        if haskey(transformer_line_ratings, line)
            @constraint(m, [t in indeces, phase in phases_for_each_line[line]],             m[:dvPline][line, phase, t] <= transformer_limit_kw(line, phase) + m[:dvTransformerPowerViolationSimplePowerBalance][line, t])
                        @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] >= -transformer_limit_kw(line, phase) - m[:dvTransformerPowerViolationSimplePowerBalance][line, t])
            for t in indeces
                            add_to_expression!(m[:TransformerPowerViolationCost], Multinode_Inputs.cost_per_transformer_power_violation, m[:dvTransformerPowerViolationSimplePowerBalance][line, t])
            end
        else
            @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] <= transformer_limit_kw(line, phase))
            @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] >= -transformer_limit_kw(line, phase))
        end
    end
    
    # Add constraints for maximum power through each line. The power flow variables are per phase, so the limit for each phase of a line is the current rating of the line multiplied by the line-to-neutral voltage (LineInfo[line]["maximum_power_kw"] is also the limit for each phase)
    if Multinode_Inputs.model_line_upgrades
        print("Adding simple power balance constraints to allow for line upgrades")
        line_upgrade_options_each_line = CreateDictionaryOfLineUpgradeOptions(Multinode_Inputs, ExistingLineAmpsFromDataEng(data_eng, Multinode_Inputs))
        for line in lines

            if line in keys(line_upgrade_options_each_line)
              
                # Note: line amperage ratings are for each conductor in a multiphase system. The limit for each phase is the current rating multiplied by the line-to-neutral voltage from the PMD model
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], dvPline[line, phase, t] <= m[:line_max_amps][line] * LineInfo[line]["line_to_neutral_voltage_kv"])
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], dvPline[line, phase, t] >= -m[:line_max_amps][line] * LineInfo[line]["line_to_neutral_voltage_kv"])

            elseif line in keys(transformer_busses)
                # Note: the transformer power rating is divided evenly across the phases of the transformer
                add_transformer_line_limits(line)
            else
                if LineInfo[line]["maximum_power_kw"] == Inf
                    line_max_power = 1000000000 #LineInfo[line]["maximum_power_kw"]
                    if Multinode_Inputs.display_information_during_modeling_run
                        print("\n Line max power for line $(line) is infinite, setting the line_max_power for $(line) to $(line_max_power)")
                    end
                else
                    line_max_power = LineInfo[line]["maximum_power_kw"]
                end
                
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] <= line_max_power) # Defines the maximum real power flow through the line
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] >= -line_max_power)
            end
        end
    else
        print("\n Line and phase information, shown if display_information_during_modeling_run is set to true in the inputs dictionary: [")

        # If line flow violations are allowed, the flow on the lines with a rating can be above the rating (up to allowed_line_flow_fraction_increase) at a cost for each kW above the rating. 
        # There is one violation variable for each line and time step, which is the largest violation of the phases of the line
        lines_with_flow_violations = String[]
        if Multinode_Inputs.allow_line_flow_constraint_violations
            # This if statement was generated with the assistance of AI.
            lines_with_flow_violations = sort([line for line in lines if !(line in keys(transformer_busses)) && haskey(LineInfo, line) && isfinite(LineInfo[line]["rated_power_kw"])])
            allowed_fraction = Multinode_Inputs.allowed_line_flow_fraction_increase
            if !isempty(lines_with_flow_violations)
                @variable(m, dvLineFlowViolationSimplePowerBalance[line in lines_with_flow_violations, t in indeces], lower_bound = 0, upper_bound = LineInfo[line]["rated_power_kw"] * allowed_fraction)
            end
        end

        for line in lines
            Multinode_Inputs.display_information_during_modeling_run ? print("The line is: $(line) which has phases: $(phases_for_each_line[line]), ") : nothing

            if line in keys(transformer_busses)
                if Multinode_Inputs.display_information_during_modeling_run
                    print("  this is a line that was derived from a transformer")
                end
                add_transformer_line_limits(line)
            elseif line in lines_with_flow_violations
                # This elseif statement was generated with the assistance of AI.
                rated_power = LineInfo[line]["rated_power_kw"]
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]],                 m[:dvPline][line, phase, t] <= rated_power + m[:dvLineFlowViolationSimplePowerBalance][line, t])
                                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] >= -rated_power - m[:dvLineFlowViolationSimplePowerBalance][line, t])
                for t in indeces
                                    add_to_expression!(m[:LineFlowViolationCost], Multinode_Inputs.line_flow_violation_cost, m[:dvLineFlowViolationSimplePowerBalance][line, t])
                end
            else
                if LineInfo[line]["maximum_power_kw"] == Inf
                    line_max_power = 1000000000 #LineInfo[line]["maximum_power_kw"]
                else
                    line_max_power = LineInfo[line]["maximum_power_kw"]
                end
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] <= line_max_power) # Defines the maximum real power flow through the line
                @constraint(m, [t in indeces, phase in phases_for_each_line[line]], m[:dvPline][line, phase, t] >= -line_max_power)
                #@constraint(m, m[:dvQline][line, t] <= )
                #@constraint(m, m[:dvQline][line, t] >= 0)
            end
        end
        print("\n]")
    end
    
    counter = 0

    # ----- Start of section of code that was generated with the assistance of AI
    # The phases that each REopt node uses. In a single phase model, the phase numbers are not used, so the node uses the phases of its bus. 
    # In a multi-phase model, the node's power is split across the phases defined for the node (as is done when the node is linked to PMD), and the other phases of the bus have no injection
    REopt_node_phases = Dict{String, Vector{Int}}()
    for p in REoptInputs_Combined
        node_name = string(p.s.site.node)
        if node_name in string.(REopt_nodes)
            bus_phases = BusPhasesForREoptNode(phases_for_each_bus, node_name)
            if Multinode_Inputs.number_of_phases == 1
                REopt_node_phases[node_name] = collect(bus_phases)
            else
                node_phases = collect(p.s.settings.phase_numbers)
                if !all(phase -> phase in bus_phases, node_phases)
                    throw(@error("REopt node $(node_name) has the phases $(node_phases), but the bus has the phases $(bus_phases). All of the phases of a REopt node must be phases of the bus."))
                end
                REopt_node_phases[node_name] = node_phases
            end
        end
    end
    # ----- End of section of code that was generated with the assistance of AI

    # Link this simple power balance model to the REopt nodes
    Multinode_Inputs.display_information_during_modeling_run ? print("\n Information about connecting the REopt nodes to the simple power balance model") : nothing
    for (index, t) in enumerate(time_steps_without_PMD)
        counter = counter + 1
        for node in REopt_nodes  # only link the REopt nodes to PMD busses
            if string(node) != Multinode_Inputs.substation_node
                if counter in [1,2] # print information only for the first two timesteps
                    Multinode_Inputs.display_information_during_modeling_run ? print("\n Connecting REopt node $(node) to the simple power balance model") : nothing
                end
                node_phases = REopt_node_phases[string(node)]
                node_uses_unbalanced_phases = haskey(node_phase_power, string(node))
                for phase in BusPhasesForREoptNode(phases_for_each_bus, node)
                    if node_uses_unbalanced_phases
                        # "unbalanced": the power on the phase is the net power that the node's technologies and batteries allocate to the phase (see CreateUnbalancedPhasePowerForNodes). Phases of the bus that are not phases of the node have no power injection
                        phase_power = phase in node_phases ? node_phase_power[string(node)][phase, t] : 0.0
                        @constraint(m, m[:dvP][string(node), phase, index] == phase_power)
                    else
                        # This constraint assumes that multiphase nodes with loads (or generators) consume (or distribute) power evenly across each phase of the node. Phases of the bus that are not phases of the node have no power injection
                        phase_fraction = phase in node_phases ? 1/length(node_phases) : 0.0
                        @constraint(m, m[:dvP][string(node), phase, index] .== phase_fraction .* ((m[Symbol("TotalExport_"*string(node))][t]) .- TotalGridPurchaseAtNode(m, node, t)) ) # To do: double check that these variable names are correct
                    end

                    if Multinode_Inputs.display_information_during_modeling_run 
                        if t in [1,2] # print out some information for the first couple timesteps
                            print("\n For node $(node), the phases_for_each_bus are: $(phases_for_each_bus[string(node)]), and the phases of the node are $(node_phases)")
                            print("\n    The index is $(index), and the t i $(t), and the phase is $(phase)")
                            print("\n    The node uses unbalanced phase power: $(node_uses_unbalanced_phases)")
                        end
                    end
                
                end
            else
                # I don't think this is necessary because the substation node isn't part of REopt nodes
                #if counter < 3
                #    print("\n ****** Not connecting simple power balance model to REopt for node $(node), which is the substation node")
                #end
            end
        end
    end

    if Multinode_Inputs.display_information_during_modeling_run
        print("\n The phases for each bus are: $(phases_for_each_bus)")
        print("\n The REopt nodes are: $(REopt_nodes)")
    end
    REopt_node_names = string.(REopt_nodes) # The busses are strings, and the REopt nodes can be integers or strings
    # Conservation of energy for each bus
    for bus in collect(keys(connections)) # all_busses #
        bus_connections = connections[bus]
        
        if bus == Multinode_Inputs.substation_node
            # Start of section of code created by AI
            # KCL at the substation bus, with dvP[substation, phase] retained as
            # a free slack variable representing the source injection from the
            # grid. Same form as the REopt-bus KCL below, but no linkage to
            # GP/Export: dvP[sub, ph] + Σ upstream - Σ downstream = 0.
            # dvP[sub, ph] is otherwise unconstrained (declared in all_busses).
            Multinode_Inputs.display_information_during_modeling_run ? print("\n Adding KCL for substation bus $(bus)") : nothing
            for phase in phases_for_each_bus[bus]
                connections_upstream_of_same_phase = []
                for line in get(connections_upstream, string(bus), [])
                    if phase in phases_for_each_line[line]
                        push!(connections_upstream_of_same_phase, line)
                    end
                end
                connections_downstream_of_same_phase = []
                for line in get(connections_downstream, string(bus), [])
                    if phase in phases_for_each_line[line]
                        push!(connections_downstream_of_same_phase, line)
                    end
                end
                @constraint(m, [t in indeces], m[:dvP][bus, phase, t] + sum(m[:dvPline][line, phase, t] for line in connections_upstream_of_same_phase; init=0) - sum(m[:dvPline][line, phase, t] for line in connections_downstream_of_same_phase; init=0) == 0)
            end
            # End of code segment created by AI
            
        elseif bus in REopt_node_names # for buses that have an associated REopt node
            Multinode_Inputs.display_information_during_modeling_run ? print("\n Adding constraint for REopt bus $(bus):") : nothing
            if length(connections_downstream[bus]) > 0
                Multinode_Inputs.display_information_during_modeling_run ? print(" mid-branch") : nothing
                # For nodes that have upstream and downstream lines
                    # This code assumes that the network has been defined correctly such that the phases on the lines are connected correctly to the phases on each bus
                for phase in phases_for_each_bus[bus]

                    connections_upstream_of_same_phase = []
                    for line in connections_upstream[string(bus)]
                        if phase in phases_for_each_line[line]
                            push!(connections_upstream_of_same_phase, line)
                        end
                    end

                    connections_downstream_of_same_phase = []
                    for line in connections_downstream[string(bus)]
                        if phase in phases_for_each_line[line]
                            push!(connections_downstream_of_same_phase, line)
                        end
                    end

                    @constraint(m, [t in indeces], m[:dvP][bus, phase, t] + sum(m[:dvPline][line, phase, t] for line in connections_upstream_of_same_phase) - sum(m[:dvPline][line, phase, t] for line in connections_downstream_of_same_phase) == 0)
                end
            else # This else might not be used because all busses should be in the keys of the connections_downstream
                Multinode_Inputs.display_information_during_modeling_run ? print(" at the end of a branch") : nothing
                # For nodes that are at the end of branch
                    # This code assumes that the network has been defined correctly such that the phases on the lines are connected correctly to the phases on each bus
            
                for phase in phases_for_each_bus[bus]
                    connections_upstream_of_same_phase = []
                    for line in connections_upstream[string(bus)]
                        if phase in phases_for_each_line[line]
                            push!(connections_upstream_of_same_phase, line)
                        end
                    end
                    @constraint(m, [t in indeces], m[:dvP][bus, phase, t] + sum(m[:dvPline][line, phase, t] for line in connections_upstream_of_same_phase) == 0)
                end
            end
            
        else # for buses in the model without a REopt node
            Multinode_Inputs.display_information_during_modeling_run ? print("\n Adding constraint for non-REopt bus $(bus):") : nothing
            if length(connections_downstream[bus]) > 0
                Multinode_Inputs.display_information_during_modeling_run ? print(" mid-branch") : nothing

                for phase in phases_for_each_bus[bus]
                    connections_upstream_of_same_phase = []
                    for line in connections_upstream[string(bus)]
                        if phase in phases_for_each_line[line]
                            push!(connections_upstream_of_same_phase, line)
                        end
                    end

                    connections_downstream_of_same_phase = []
                    for line in connections_downstream[string(bus)]
                        if phase in phases_for_each_line[line]
                            push!(connections_downstream_of_same_phase, line)
                        end
                    end
                    @constraint(m, [t in indeces], sum(m[:dvPline][line, phase, t] for line in connections_upstream_of_same_phase) - sum(m[:dvPline][line, phase, t] for line in connections_downstream_of_same_phase) == 0)
                end
            else
                Multinode_Inputs.display_information_during_modeling_run ? print(" at the end of a branch") : nothing
                
                for phase in phases_for_each_bus[bus]
                    connections_upstream_of_same_phase = []
                    for line in connections_upstream[string(bus)]
                        if phase in phases_for_each_line[line]
                            push!(connections_upstream_of_same_phase, line)
                        end
                    end
                    @constraint(m, [t in indeces], sum(m[:dvPline][line, phase, t] for line in connections_upstream_of_same_phase) == 0)
                end
            end
        end
    end

    return connections, connections_upstream, connections_downstream
end


function AddLineRatedPowerToLineInfo!(LineInfo, Multinode_Inputs, data_eng)
    # Note: This function was generated with the assistance of AI.
    # Adds the "rated_power_kw" to the LineInfo of each line: the rating of the line (the emergamps that PMD assigns to the line) as the power for each phase (kW). The "maximum_power_kw" of the lines is the 
    # largest flow that is allowed when line flow violations are allowed, which is the rating increased by allowed_line_flow_fraction_increase (see ApplyLineFlowViolationSettingsToDataEng!). 
    # Lines without a current limit (including the branches that represent transformers) have a rating of Inf.
    multiplier = 1 + Multinode_Inputs.allowed_line_flow_fraction_increase
    for (line, info) in LineInfo
        if haskey(get(data_eng, "line", Dict()), line) && isfinite(info["maximum_power_kw"])
            info["rated_power_kw"] = info["maximum_power_kw"] / multiplier
        else
            info["rated_power_kw"] = Inf
        end
    end
end


function AddLineFlowViolationsToPMDTimesteps(pm, Multinode_Inputs, LineInfo)
    # Note: This function was generated with the assistance of AI.
    m = pm.model
    PMD_time_steps = collect(1:length(Multinode_Inputs.PMD_time_steps))
    allowed_fraction = Multinode_Inputs.allowed_line_flow_fraction_increase
    rated_lines = sort([line for (line, info) in LineInfo if isfinite(info["rated_power_kw"])])

    if isempty(rated_lines)
        return
    end

    @variable(m, dvLineFlowViolationPMD[line in rated_lines, ts in PMD_time_steps], lower_bound = 0, upper_bound = LineInfo[line]["rated_power_kw"] * allowed_fraction)

    for line in rated_lines
        rated_power = LineInfo[line]["rated_power_kw"]
        i = LineInfo[line]["index"]
        timestep_for_network_data = 1 # the network configuration is collected from time step 1, which assumes that the network is not changing
        branch = PowerModelsDistribution.ref(pm, timestep_for_network_data, :branch, i)
        f_idx = (i, branch["f_bus"], branch["t_bus"])
        t_idx = (i, branch["t_bus"], branch["f_bus"])

        for ts in PMD_time_steps
            violation = dvLineFlowViolationPMD[line, ts]
            p_fr = [PowerModelsDistribution.var(pm, ts, :p, f_idx)[c] for c in branch["f_connections"]]
            p_to = [PowerModelsDistribution.var(pm, ts, :p, t_idx)[c] for c in branch["t_connections"]]
            # The vectors are indexed by position, because the connection numbers are not necessarily 1, 2, 3
            for p_end in (p_fr, p_to), k in eachindex(p_end)
                @constraint(m, p_end[k] <= rated_power + violation)
                @constraint(m, p_end[k] >= -rated_power - violation)
            end
            add_to_expression!(m[:LineFlowViolationCost], Multinode_Inputs.line_flow_violation_cost, violation)
        end
    end
end


function AddLineRatingConstraintsToPMDTimesteps(pm, LineInfo, number_of_time_steps)
    # Note: This function was generated with the assistance of AI.
    m = pm.model
    for (line, info) in LineInfo
        rated_power = get(info, "rated_power_kw", Inf)
        if !isfinite(rated_power)
            continue
        end
        i = info["index"]
        branch = PowerModelsDistribution.ref(pm, 1, :branch, i) # the network configuration is collected from time step 1, which assumes that the network is not changing
        f_idx = (i, branch["f_bus"], branch["t_bus"])
        t_idx = (i, branch["t_bus"], branch["f_bus"])
        for ts in 1:number_of_time_steps
            p_fr = [PowerModelsDistribution.var(pm, ts, :p, f_idx)[c] for c in branch["f_connections"]]
            p_to = [PowerModelsDistribution.var(pm, ts, :p, t_idx)[c] for c in branch["t_connections"]]
            for p_end in (p_fr, p_to), k in eachindex(p_end)
                @constraint(m, p_end[k] <= rated_power)
                @constraint(m, p_end[k] >= -rated_power)
            end
        end
    end
end


function Build_REopt_and_Link_To_PMD(pm, Multinode_Inputs, REopt_inputs_combined, data_math_mn, data_eng; ResilienceSimulator=false, ResilienceEventLength_Timesteps=0, allow_upgrades=false)
    
    m = pm.model   
    REopt_nodes = REopt.GenerateREoptNodesList(Multinode_Inputs)
    REoptInputs_Combined = REopt_inputs_combined 
    Multinode_Inputs.display_information_during_modeling_run ? print("\n The REopt nodes are: $(REopt_nodes)") : nothing
    print("\n Building the REopt model\n")
    REopt.build_reopt!(m, REoptInputs_Combined, Multinode_Inputs) # Pass the PMD JuMP model (with the PowerModelsDistribution variables and constraints) as the JuMP model that REopt should build onto
    
    CreateREoptTotalExportVariables(m, REoptInputs_Combined)

    # Cache dictionaries that would otherwise be recomputed inside many helpers
    phases_for_each_line = create_dictionary_of_phases_for_each_line(data_eng)
    phases_for_each_bus = create_dictionary_of_phases_for_each_bus(data_eng)
    gen_name2ind, load_phase_dictionary, gen_ind_e_to_REopt_node = generate_PMD_information(Multinode_Inputs, REopt_nodes, REoptInputs_Combined, data_math_mn)

    REoptTimeSteps = collect(1:(Multinode_Inputs.time_steps_per_hour * 8760))

    # For the nodes that use the "unbalanced" phase_balancing_approach_for_multiphase_node_export, allocate the node's power to its phases. The phase powers are needed at the PMD time steps, 
    # and at the other time steps if the simple power balance model is used
    use_simple_power_balance = Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD && (ResilienceSimulator == false)
    time_steps_for_phase_power = use_simple_power_balance ? REoptTimeSteps : Multinode_Inputs.PMD_time_steps
    node_phase_power = CreateUnbalancedPhasePowerForNodes(m, Multinode_Inputs, REoptInputs_Combined, REopt_nodes, time_steps_for_phase_power)

    REopt_gen_ind_e, load_phase_dictionary, gen_ind_e_to_REopt_node = LinkREoptAndPMD(pm, m, data_math_mn, Multinode_Inputs, REopt_nodes, REoptInputs_Combined; gen_name2ind=gen_name2ind, load_phase_dictionary=load_phase_dictionary, gen_ind_e_to_REopt_node=gen_ind_e_to_REopt_node, node_phase_power=node_phase_power)
    LineInfo = CreateLineInfoDictionary(Multinode_Inputs, pm, data_math_mn)
    if Multinode_Inputs.allow_line_flow_constraint_violations && !ResilienceSimulator
        AddLineRatedPowerToLineInfo!(LineInfo, Multinode_Inputs, data_eng)
        @expression(m, LineFlowViolationCost, JuMP.AffExpr(0.0)) # The cost of the line flow violations, which is added to by the functions that add the violation variables
        AddLineFlowViolationsToPMDTimesteps(pm, Multinode_Inputs, LineInfo)
    end
    # If transformer upgrades are modeled, the variables for the upgrades are created first so that the limits of the transformers (below) can use the rating that is chosen for each upgradable transformer
    transformer_rating_overrides = Dict{String, Any}()
    if allow_upgrades == true && Multinode_Inputs.model_transformer_upgrades == true
        pm, transformer_upgrade_options_each_transformer = model_transformer_upgrades(pm, Multinode_Inputs, data_eng)
        transformer_rating_overrides = m[:TransformerUpgradeRatingKwPerPhase]
    end
    if Multinode_Inputs.allow_transformer_power_violation && !ResilienceSimulator
        @expression(m, TransformerPowerViolationCost, JuMP.AffExpr(0.0)) # The cost of the transformer power violations, which is added to by the functions that add the violation variables
        m[:TransformerPowerRatedKw] = Dict{String, Float64}() # The rating (kW for each phase) of each transformer with violation variables (for the results)
        AddTransformerPowerLimitsToPMDTimesteps(pm, data_eng, data_math_mn; Multinode_Inputs = Multinode_Inputs, allow_violations = true)
    else
        AddTransformerPowerLimitsToPMDTimesteps(pm, data_eng, data_math_mn; rating_per_phase_kw_override = transformer_rating_overrides)
    end
    
    line_upgrade_options_each_line = "N/A"
    
    # Only allow for upgrades and add simple power balance constraints if not running the resilience simulator

    if allow_upgrades == true
        if Multinode_Inputs.model_line_upgrades == true
            pm, line_upgrade_options_each_line = model_line_upgrades(pm, Multinode_Inputs, LineInfo, data_eng)          
        end
    end
        
    if use_simple_power_balance
        # Don't apply these constraints if the resilience simulator is being used because the resilience simulator applies PMD constraints to all time steps
        connections, connections_upstream, connections_downstream = AddSimplePowerBalanceConstraintsToNonPMDTimesteps(Multinode_Inputs, REoptInputs_Combined, pm, m, REoptTimeSteps, LineInfo, REopt_nodes, data_eng; phases_for_each_line=phases_for_each_line, phases_for_each_bus=phases_for_each_bus, node_phase_power=node_phase_power)
    else
        connections = "N/A"
        connections_upstream = "N/A" 
        connections_downstream = "N/A"
    end

    ApplyAdditionalEquipmentConstraints(Multinode_Inputs, REoptInputs_Combined, pm, m, REoptTimeSteps, LineInfo, ResilienceSimulator, ResilienceEventLength_Timesteps, data_eng; phases_for_each_line=phases_for_each_line)
    
    LinkFacilityMeterNodeToSubstationPower(m, pm, Multinode_Inputs, REoptInputs_Combined, LineInfo, REopt_gen_ind_e, REoptTimeSteps, REopt_nodes, data_math_mn, data_eng; phases_for_each_line=phases_for_each_line, gen_name2ind=gen_name2ind, load_phase_dictionary=load_phase_dictionary, gen_ind_e_to_REopt_node=gen_ind_e_to_REopt_node)
    
    if Multinode_Inputs.generators_only_run_during_grid_outage == true
        LimitGeneratorOperatingTimes(m, Multinode_Inputs, REoptInputs_Combined)
    end

    return LineInfo, data_math_mn, REoptInputs_Combined, pm, load_phase_dictionary, gen_ind_e_to_REopt_node, REopt_gen_ind_e, line_upgrade_options_each_line, connections, connections_upstream, connections_downstream
end


function add_objective(pm, Multinode_Inputs, REoptInputs_Combined)

    @expression(pm.model, Costs, sum(pm.model[Symbol(string("Costs_", p.s.site.node))] for p in REoptInputs_Combined) )
    
    if Multinode_Inputs.model_line_upgrades
        @info "Including the line upgrade costs in the Costs expression"
        lines_for_upgrades = create_list_of_upgradable_lines(Multinode_Inputs)

        @variable(pm.model, total_line_upgrade_cost >= 0)
        @constraint(pm.model, pm.model[:total_line_upgrade_cost] == sum(pm.model[:line_cost][line] for line in lines_for_upgrades))

        add_to_expression!(Costs, pm.model[:total_line_upgrade_cost])
    end

    if Multinode_Inputs.model_transformer_upgrades && haskey(pm.model, :transformer_cost)
        @info "Including the transformer upgrade costs in the Costs expression"
        transformers_for_upgrades = create_list_of_upgradable_transformers(Multinode_Inputs)

        @variable(pm.model, total_transformer_upgrade_cost >= 0)
        @constraint(pm.model, pm.model[:total_transformer_upgrade_cost] == sum(pm.model[:transformer_cost][transformer] for transformer in transformers_for_upgrades))

        add_to_expression!(Costs, pm.model[:total_transformer_upgrade_cost])
    end
    
    if Multinode_Inputs.allow_bus_voltage_violations
        @info "Allowing bus voltage violations"
        add_bus_voltage_violation_to_the_model(pm, Multinode_Inputs)
        add_to_expression!(Costs, pm.model[:dvBusVoltageViolationCost])
    end

    if Multinode_Inputs.allow_line_flow_constraint_violations && haskey(pm.model, :LineFlowViolationCost)
        @info "Including the line flow violation costs in the Costs expression"
        add_to_expression!(Costs, pm.model[:LineFlowViolationCost])
    end

    if Multinode_Inputs.allow_transformer_power_violation && haskey(pm.model, :TransformerPowerViolationCost)
        @info "Including the transformer power violation costs in the Costs expression"
        add_to_expression!(Costs, pm.model[:TransformerPowerViolationCost])
    end
    
    # Account for any add_soc_incentive inputs that are set to true for the REopt inputs
    @expression(pm.model, ObjectivePenalties, JuMP.AffExpr(0.0))
    for p in REoptInputs_Combined
        # Note: this for statement and the ObjectivePenalties expression were added with the assistance of AI
        if !isempty(p.s.storage.types.elec) && p.s.settings.add_soc_incentive
            add_to_expression!(pm.model[:ObjectivePenalties], -1 * sum(
                pm.model[Symbol("dvStoredEnergy_"*string(p.s.site.node))][b, ts] for b in p.s.storage.types.elec, ts in p.time_steps
            ) / (8760. / p.hours_per_time_step))
        end
    end

    @objective(pm.model, Min, pm.model[:Costs] + pm.model[:ObjectivePenalties]) # Define the optimization objective

end


function create_bus_info_dictionary(pm)
      # Creates a dictionary with the bus names and corresponding indeces for the :w decision variable (which is the voltage squared decision variable)
      BusInfo = Dict([])
      NumberOfBusses = length(PowerModelsDistribution.ref(pm,1,:bus))
      for i in 1:NumberOfBusses
          BusData = PowerModelsDistribution.ref(pm, 1, :bus, i)
          BusInfo[BusData["name"]] = Dict(["index"=>BusData["index"], "terminals"=>BusData["terminals"], "bus_i"=>BusData["bus_i"], "vbase"=>BusData["vbase"]]) 
      end
      return BusInfo
end


function add_bus_voltage_violation_to_the_model(pm, Multinode_Inputs)
    model = pm.model
    
    BusInfo = create_bus_info_dictionary(pm)

    bus_names = collect(keys(BusInfo))

    PMD_time_steps = collect(1:length(Multinode_Inputs.PMD_time_steps))
     
    # Create the voltage violation binary variables
    @variable(pm.model, binBusVoltageViolation[bus_names, PMD_time_steps], Bin)

    # Add contraints
    for PMD_time_step in PMD_time_steps
        for bus_name in bus_names
            index = BusInfo[bus_name]["index"]
            voltage_squared = [PowerModelsDistribution.var(pm, PMD_time_step, :w, index)[terminal] for terminal in BusInfo[bus_name]["terminals"]]
            
            if Multinode_Inputs.display_information_during_modeling_run 
                # print out information to understand the approach in the code:
                #print("\n For bus $(bus_name) the terminals are: ")
                #print(BusInfo[bus_name]["terminals"])
                #print("\n For bus $(bus_name) the voltage_squared variable is: ")
                #print(voltage_squared)
                #index_temp = findall(x -> x== BusInfo[bus_name]["terminals"][1], BusInfo[bus_name]["terminals"])[1]
                #print("The index in voltage_squared for terminal $(BusInfo[bus_name]["terminals"][1]) is $(index_temp) ")
            end

            for terminal in BusInfo[bus_name]["terminals"]
                terminal_index = findall(x -> x== terminal, BusInfo[bus_name]["terminals"])[1]
                @constraint(model, voltage_squared[terminal_index] <= (Multinode_Inputs.bus_per_unit_voltage_target_upper_bound^2) + model[:binBusVoltageViolation][bus_name, PMD_time_step] * 100) # multiply by 100 to make the possible voltage very large
                @constraint(model, voltage_squared[terminal_index] >= (Multinode_Inputs.bus_per_unit_voltage_target_lower_bound^2) * (1 - model[:binBusVoltageViolation][bus_name, PMD_time_step])) # If the binary is one, then the voltage squared can go to zero
            end

        end
    end

    # Calculate the total cost of the bus voltage violations
    @variable(model, dvBusVoltageViolationCost, lower_bound = 0)

    @constraint(model, model[:dvBusVoltageViolationCost] == Multinode_Inputs.cost_per_voltage_violation_per_timestep * sum(model[:binBusVoltageViolation][bus_name, PMD_time_step] for bus_name in bus_names, PMD_time_step in PMD_time_steps))

end


function ApplyAdditionalEquipmentConstraints(Multinode_Inputs, REoptInputs_Combined, pm, m, REoptTimeSteps, LineInfo, ResilienceSimulator, ResilienceEventLength_Timesteps, data_eng; phases_for_each_line=nothing)
    # Apply a variety of grid import and/or export constraints:
    
    # Restrict power flow from the substation if the multinode type is offgrid
    if Multinode_Inputs.multinode_type == "Offgrid" 
        RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, Multinode_Inputs.substation_line, REoptTimeSteps, LineInfo, data_eng; Off_Grid=true, phases_for_each_line=phases_for_each_line)
    end
    
    # Define limits on grid import and export
    if Multinode_Inputs.allow_export_beyond_substation == false # Prevent power from being exported to the grid beyond the facility meter:
        print("\n Prohibiting power export at the substation")
        #RestrictLinePowerFlow(Multinode_Inputs, pm, m, Multinode_Inputs.substation_line, REoptTimeSteps, LineInfo; Prevent_Export=true) # This constraint is handled by other constraints below
    elseif Multinode_Inputs.substation_export_limit != ""
        print("\n Applying a limit to the power export at the substation")
        RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, Multinode_Inputs.substation_line, REoptTimeSteps, LineInfo, data_eng; Substation_Export_Limit = Multinode_Inputs.substation_export_limit, phases_for_each_line=phases_for_each_line)
    end 
    
    if isfinite(Multinode_Inputs.substation_import_limit) # An infinite import limit means that there is no limit
        print("\n Applying a limit to the power import from the substation")
        RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, Multinode_Inputs.substation_line, REoptTimeSteps, LineInfo, data_eng; Substation_Import_Limit = Multinode_Inputs.substation_import_limit, phases_for_each_line=phases_for_each_line)
    end 
    
    # Apply a grid outage to the model (the outage time steps of all of the resilience scenarios with a substation outage are combined, so that the constraints are only added once for each time step)
    substation_outages = GridOutageTimeStepsFromResilienceScenarios(Multinode_Inputs.resilience_scenarios)
    if !isempty(substation_outages)
        RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, Multinode_Inputs.substation_line, substation_outages, LineInfo, data_eng; Grid_Outage=true, ResilienceSimulator = ResilienceSimulator, ResilienceEventLength_Timesteps = ResilienceEventLength_Timesteps, phases_for_each_line=phases_for_each_line)
    end
    
    # De-energized lines: the lines that the resilience scenarios list in "deenergized_lines" cannot carry any power flow during the time steps of the scenario (the applicable_timesteps_in_optimization)
    for (scenario_name, scenario) in Multinode_Inputs.resilience_scenarios
        deenergized_lines = DeenergizedLinesFromResilienceScenario(scenario)
        if !isempty(deenergized_lines)
            scenario_timesteps = FlattenTimeSteps(scenario["applicable_timesteps_in_optimization"])
            print("\n Applying zero power flow to the de-energized lines of resilience scenario $(scenario_name): $(deenergized_lines)")
            for line in deenergized_lines
                RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, line, scenario_timesteps, LineInfo, data_eng; Switches_Open=true, ResilienceSimulator = ResilienceSimulator, ResilienceEventLength_Timesteps = ResilienceEventLength_Timesteps, phases_for_each_line=phases_for_each_line)
            end
        end
    end
    
    # De-energized transformers: the transformers that the resilience scenarios list in "deenergized_transformers" cannot carry any power during the time steps of the scenario
    for (scenario_name, scenario) in Multinode_Inputs.resilience_scenarios
        deenergized_transformers = DeenergizedTransformersFromResilienceScenario(scenario)
        if !isempty(deenergized_transformers)
            scenario_timesteps = FlattenTimeSteps(scenario["applicable_timesteps_in_optimization"])
            print("\n Applying zero power flow to the de-energized transformers of resilience scenario $(scenario_name): $(deenergized_transformers)")
            AddZeroPowerForDeenergizedTransformers(Multinode_Inputs, pm, data_eng, deenergized_transformers, scenario_timesteps; ResilienceSimulator = ResilienceSimulator, ResilienceEventLength_Timesteps = ResilienceEventLength_Timesteps)
        end
    end
    
    # De-energized generation and storage: the assets that the resilience scenarios list in "deenergized_energy_generation_and_storage" cannot transfer any power during the time steps of the scenario
    for (scenario_name, scenario) in Multinode_Inputs.resilience_scenarios
        deenergized_assets = DeenergizedGenerationAndStorageFromResilienceScenario(scenario)
        if !isempty(deenergized_assets)
            scenario_timesteps = FlattenTimeSteps(scenario["applicable_timesteps_in_optimization"])
            print("\n Applying zero power transfer to the de-energized generation and storage of resilience scenario $(scenario_name): $(deenergized_assets)")
            AddZeroPowerForDeenergizedGenerationAndStorage(m, REoptInputs_Combined, deenergized_assets, scenario_timesteps)
        end
    end
    
    # Add switch operations to the model
        # Note: the switch capability in PMD is not used currently in this model, but the switch openings are modeling with these constraints
    if Multinode_Inputs.model_switches
        print("\n Switches are included in the model")
        for switch in keys(Multinode_Inputs.default_position_of_switches)
            RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, switch, Multinode_Inputs.switch_open_timesteps[switch], LineInfo, data_eng; Switches_Open=true, phases_for_each_line=phases_for_each_line)
            # Don't need to add new constraints if the switches are closed, so this this function call is unnecessary: RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, switch, Multinode_Inputs.switch_closed_timesteps[switch], LineInfo, data_eng; Switches_Open=false, phases_for_each_line=phases_for_each_line)
        end
    end
    
end


function LinkFacilityMeterNodeToSubstationPower(m, pm, Multinode_Inputs, REoptInputs_Combined, LineInfo, REopt_gen_ind_e, REoptTimeSteps, REopt_nodes, data_math_mn, data_eng; phases_for_each_line=nothing, gen_name2ind=nothing, load_phase_dictionary=nothing, gen_ind_e_to_REopt_node=nothing)
    # Link export through the substation to the utility tariff on the facility meter node
    
    PMDTimeSteps_InREoptTimes = Multinode_Inputs.PMD_time_steps
    buses = REopt_nodes

    if gen_name2ind === nothing || load_phase_dictionary === nothing || gen_ind_e_to_REopt_node === nothing
        gen_name2ind, load_phase_dictionary, gen_ind_e_to_REopt_node = generate_PMD_information(Multinode_Inputs, REopt_nodes, REoptInputs_Combined, data_math_mn)
    end

    if Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
        time_steps_without_PMD = setdiff(REoptTimeSteps, Multinode_Inputs.PMD_time_steps)
    else
        time_steps_without_PMD = 0
    end

    if phases_for_each_line === nothing
        phases_for_each_line = create_dictionary_of_phases_for_each_line(data_eng)
    end

    # Precompute O(1) lookups for PMD timestep index and simple power balance timestep index
    pmd_index_of = Dict(t => i for (i, t) in enumerate(PMDTimeSteps_InREoptTimes))
    simple_pb_index_of = isa(time_steps_without_PMD, AbstractVector) ?
        Dict(t => i for (i, t) in enumerate(time_steps_without_PMD)) :
        Dict{Int,Int}()

    for p in REoptInputs_Combined
        if string(p.s.site.node) == p.s.settings.facilitymeter_node

            Multinode_Inputs.display_information_during_modeling_run ? print("\n The export bins for the facility meter node are: $(p.export_bins_by_tech["PV"]) \n") : nothing
            
            i = LineInfo[lowercase(Multinode_Inputs.substation_line)]["index"]
                # Based off of code in line 470 of PMD's src>core>constraint_template
                timestep = 1 # collect the network configuration information from timestep 1, which assumes that the network is not changing (fair to assume with the REopt integration)
                branch = PowerModelsDistribution.ref(pm, timestep, :branch, i)
                f_bus = branch["f_bus"]
                t_bus = branch["t_bus"]
                f_connections = branch["f_connections"]
                t_connections = branch["t_connections"]
                f_idx = (i, f_bus, t_bus)
                t_idx = (i, t_bus, f_bus)
    
            @variable(m, binSubstationPositivePowerFlow[ts in REoptTimeSteps], Bin)
            @variable(m, dvSubstationPowerFlow[ts in REoptTimeSteps])
                        
            for timestep in REoptTimeSteps
                
                @constraint(m, m[:dvSubstationPowerFlow][timestep] <= m[:binSubstationPositivePowerFlow][timestep] * 1000000 )
                @constraint(m, m[:dvSubstationPowerFlow][timestep] >=  (1 - m[:binSubstationPositivePowerFlow][timestep]) * -1000000 )

                if Multinode_Inputs.allow_export_beyond_substation == true
                    # Set the power flowing through the line from the substation to be the grid purchase minus the dvProductionToGrid for node 15
                    #TODO: make this compatible with three phase power- I believe p_fr[1] only refers to the first phase: might be able to say:  p_fr .>= 0   with the period
                    
                    if haskey(pmd_index_of, timestep)
                        
                        PMD_time_step = pmd_index_of[timestep]

                        p_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :p, f_idx)[c] for c in f_connections]
                        p_to = [PowerModelsDistribution.var(pm, PMD_time_step, :p, t_idx)[c] for c in t_connections]
                        
                        if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                            q_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :q, f_idx)[c] for c in f_connections]
                            q_to = [PowerModelsDistribution.var(pm, PMD_time_step, :q, t_idx)[c] for c in t_connections]
                        end

                        @constraint(m, m[:dvSubstationPowerFlow][timestep] == sum(p_fr))
                    
                    elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD      
                        simple_power_balance_timestep = simple_pb_index_of[timestep]
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] == sum(m[:dvPline][lowercase(Multinode_Inputs.substation_line), phase, simple_power_balance_timestep] for phase in phases_for_each_line[lowercase(Multinode_Inputs.substation_line)]))
                        
                    else
                        # Instead of using the line flow from PMD or the simple power balance model, consider the total system inflow/outflow to be based on a lumped-element model, which sums all power inflows and outflows for each node
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] ==
                            (-sum(m[Symbol("TotalExport_"*string(node))][timestep] for node in REopt_nodes) + 
                            sum(TotalGridPurchaseAtNode(m, node, timestep) for node in REopt_nodes)))
                    end

                    @constraint(m, m[:dvSubstationPowerFlow][timestep] == (sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers) - 
                                                                                sum(m[Symbol("dvProductionToGrid_"*p.s.settings.facilitymeter_node)]["PV", u, timestep] for u in p.export_bins_by_tech["PV"]))) 
            
                    # The import limit is used with the binary to prevent simultaneous import and export. An infinite limit (no limit) is replaced with the same large number used for dvSubstationPowerFlow (Inf * a variable cannot be used in a constraint)
                    @constraint(m, sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers) <= min(Multinode_Inputs.substation_import_limit, 1000000) * m[:binSubstationPositivePowerFlow][timestep])
                    
                    @constraint(m, sum(m[Symbol("dvProductionToGrid_"*p.s.settings.facilitymeter_node)]["PV", u, timestep] for u in p.export_bins_by_tech["PV"]) <= Multinode_Inputs.substation_export_limit * (1 - m[:binSubstationPositivePowerFlow][timestep]))
                    
                    @constraint(m, sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers) >= 0)
                    
                    @constraint(m, sum(m[Symbol("dvProductionToGrid_"*p.s.settings.facilitymeter_node)]["PV", u, timestep] for u in p.export_bins_by_tech["PV"]) >= 0)
                                    
                else                  
                    @constraint(m, sum(m[Symbol("dvProductionToGrid_"*p.s.settings.facilitymeter_node)]["PV", u, timestep] for u in p.export_bins_by_tech["PV"]) == 0)

                    if haskey(pmd_index_of, timestep)
                        PMD_time_step = pmd_index_of[timestep]

                        p_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :p, f_idx)[c] for c in f_connections]
                        p_to = [PowerModelsDistribution.var(pm, PMD_time_step, :p, t_idx)[c] for c in t_connections]
                        
                        if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                            q_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :q, f_idx)[c] for c in f_connections]
                            q_to = [PowerModelsDistribution.var(pm, PMD_time_step, :q, t_idx)[c] for c in t_connections]
                        end

                        @constraint(m, sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers) == sum(p_fr))
                        
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] == sum(p_fr)) 
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] >= 0) 
                    
                    elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
                        simple_power_balance_timestep = simple_pb_index_of[timestep]
                        
                        @constraint(m, sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers) == sum(m[:dvPline][lowercase(Multinode_Inputs.substation_line), phase, simple_power_balance_timestep] for phase in phases_for_each_line[lowercase(Multinode_Inputs.substation_line)]))
                        
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] == sum(m[:dvPline][lowercase(Multinode_Inputs.substation_line), phase, simple_power_balance_timestep] for phase in phases_for_each_line[lowercase(Multinode_Inputs.substation_line)]))
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] >= 0) 
                        
                    else
                        # Instead of using the line flow from PMD or simple power balance model, consider the total system inflow/outflow to be based on a lumped-element model, which sums all power inflows and outflows for each node
                        @constraint(m,
                            (sum(m[Symbol("TotalExport_"*string(node))][timestep] for node in REopt_nodes)  - 
                            sum(TotalGridPurchaseAtNode(m, node, timestep) for node in REopt_nodes)) == 
                            (sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers)))
                    
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] == (sum(m[Symbol("dvGridPurchase_"*p.s.settings.facilitymeter_node)][timestep, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers))) 
                        @constraint(m, m[:dvSubstationPowerFlow][timestep] >= 0)
                        
                    end
                end
            end
        end
    end
end


function LimitGeneratorOperatingTimes(m, Multinode_Inputs, REoptInputs_Combined)
    # Prevent the generators from generating power during times when grid power supply is available
    for p in REoptInputs_Combined
        _n = "_"*string(p.s.site.node)
        if "Generator" in p.techs.elec
            for ts in Multinode_Inputs.grid_available_timesteps
			    fix(m[Symbol("dvRatedProduction"*_n)]["Generator", ts], 0.0, force=true)
            end       
        end
    end
end


function CreateLineInfoDictionary(Multinode_Inputs, pm, data_math_mn)
    # Creates a dictionary with the line names and corresponding indeces for the :p decision variable
    LineInfo = Dict([])
    NumberOfBranches = length(PowerModelsDistribution.ref(pm,1,:branch))

    # The power base of the PMD model, which is 1 kW (see ApplyDataEngSettings), so a per unit power is equal to a power in kW
    sbase = get(data_math_mn["nw"]["1"]["settings"], "sbase", 1.0)
   
    for i in 1:NumberOfBranches
        LineData = PowerModelsDistribution.ref(pm, 1, :branch, i)
        
        branch_vbase = LineData["vbase"] # The line-to-neutral voltage base of the branch (kV)
        c_rating_a = minimum(LineData["c_rating_a"]) # The current rating of the line in per unit (the smallest rating if the phases have different ratings)

        # The maximum power for each phase of the line is the current rating multiplied by the line-to-neutral voltage. In per unit, the current rating is the 
        # current (in amps) multiplied by vbase/sbase, so the maximum power for each phase (in kW) is the per unit current rating multiplied by sbase. 
        
        maximum_power = round(c_rating_a * sbase, digits=3)
        
        line_name = LineData["name"]
        if Multinode_Inputs.display_information_during_modeling_run
            print("\n For line $(line_name), the data is max power for each phase: $(maximum_power), c_rating_a: $(c_rating_a), branch_vbase (line-to-neutral): $(branch_vbase)")
        end

        LineInfo[LineData["name"]] = Dict(["index"=>LineData["index"], 
                                           "t_bus"=>LineData["t_bus"], 
                                           "f_bus"=>LineData["f_bus"], 
                                           "c_rating_a"=>LineData["c_rating_a"], 
                                           "vbase"=>LineData["vbase"],
                                           "line_to_neutral_voltage_kv"=>branch_vbase,
                                           "maximum_power_kw"=>maximum_power # The maximum power for each phase of the line
                                           ])
    end
    return LineInfo
end


function Run_REopt_PMD_Model(pm, Multinode_Inputs, timestamp="")
    # This function runs the optimization
    
    m = pm.model

    set_optimizer(m, Multinode_Inputs.optimizer) 
    
    if string(Multinode_Inputs.optimizer) == "Xpress.Optimizer"
        @info "Setting attributes for the Xpress solver"
        set_optimizer_attribute(m, "MIPRELSTOP", Multinode_Inputs.optimizer_tolerance)
        set_optimizer_attribute(m, "OUTPUTLOG", Multinode_Inputs.log_solver_output_to_console ? 1 : 0)

        # Distinguish BAU vs main run logs. The log is saved in the current working directory (the full path is used so the message below shows where the file is)
        log_filename = isfile(timestamp*"_xpress_log.txt") ? timestamp*"_xpress_log_BAU.txt" : timestamp*"_xpress_log.txt"
        xpress_log_path = abspath(log_filename)

        log_file_set = false
        try
            JuMP.MOI.Utilities.attach_optimizer(m)
            xpress_opt = JuMP.unsafe_backend(m)
            Xpress = Base.require(Main, :Xpress)
            Xpress.setlogfile(xpress_opt.inner, xpress_log_path)
            log_file_set = true
        catch err
            @warn "Could not configure Xpress LOGFILE via the C API; the log will only appear in the console if log_solver_output_to_console=true. Error: $(err)"
        end
        if log_file_set
            @info "Xpress log will be written to $(xpress_log_path)"
        end
        
        if Multinode_Inputs.run_Xpress_model_presolve == false
            print("\n Removing the presolve step because Multinode_Inputs.run_Xpress_model_presolve was set to false")
            set_optimizer_attribute(m, "PRESOLVE", 0)
        end

    elseif string(Multinode_Inputs.optimizer) == "Gurobi.Optimizer"
        @info "Setting attributes for the Gurobi solver"
        set_optimizer_attribute(m, "MIPGap", Multinode_Inputs.optimizer_tolerance)
        set_optimizer_attribute(m, "OutputFlag", Multinode_Inputs.log_solver_output_to_console ? 1 : 0)  
        set_optimizer_attribute(m, "LogToConsole", Multinode_Inputs.log_solver_output_to_console ? 1 : 0)
    elseif string(Multinode_Inputs.optimizer) == "HiGHS.Optimizer"
        @info "Setting attributes for the HiGHS solver"
        set_optimizer_attribute(m, "mip_rel_gap", Multinode_Inputs.optimizer_tolerance)
        set_optimizer_attribute(m, "output_flag", Multinode_Inputs.log_solver_output_to_console)
        set_optimizer_attribute(m, "log_to_console", Multinode_Inputs.log_solver_output_to_console)
    else
        @info "The solver's default tolerance and log settings are being used for the optimization"
    end
    
    print("\n The optimization is starting")
    print("\n     The number of variables in the model is: ")
    print(length(all_variables(pm.model)))
    print("\n")
    # Note: the "optimize_model!" function is a wrapper from PMD and it includes some organization of the results
    results = PowerModelsDistribution.optimize_model!(pm) #  Option other fields: relax_intregrality=true, optimizer=HiGHS.Optimizer) # The default in PMD for relax_integrality is false
    print("\n The optimization is complete\n")
    
    TerminationStatus = string(results["termination_status"])
    if TerminationStatus != "OPTIMAL"
        if Multinode_Inputs.run_IIS_on_nonoptimal_models
            model = pm.model

            solver_name_str = ""
            try
                solver_name_str = lowercase(JuMP.solver_name(model))
            catch
                solver_name_str = lowercase(string(Multinode_Inputs.optimizer))
            end
            iis_supported = occursin("xpress", solver_name_str) || occursin("gurobi", solver_name_str) || occursin("cplex", solver_name_str)

            infeasible_statuses = ("INFEASIBLE", "LOCALLY_INFEASIBLE", "INFEASIBLE_OR_UNBOUNDED")

            if !(TerminationStatus in infeasible_statuses)
                println("Termination status is $(TerminationStatus); skipping IIS computation (IIS is only meaningful for infeasible models).")
            elseif !iis_supported
                println("Skipping IIS computation: the active solver ($(solver_name_str)) does not support MOI.compute_conflict!. Supported solvers include Xpress, Gurobi, and CPLEX.")
            else
                println("Computing IIS via $(solver_name_str) (this may take a while)...")
                conflict_computed = true
                try
                    MOI.compute_conflict!(JuMP.backend(model))
                catch err
                    println("compute_conflict! failed: ", err)
                    conflict_computed = false
                end

                if conflict_computed
                    conflict_status = MOI.get(JuMP.backend(model), MOI.ConflictStatus())
                    println("Conflict status: ", conflict_status)

                    if conflict_status == MOI.CONFLICT_FOUND
                        # The file is saved in the current working directory, with the same naming approach as the Xpress log
                        iis_filename = isfile(timestamp*"_iis_conflict.txt") ? timestamp*"_iis_conflict_BAU.txt" : timestamp*"_iis_conflict.txt"
                        iis_path = abspath(iis_filename)
                        println("Writing the IIS conflict file to $(iis_path)")
                        open(iis_path, "w") do io
                            # The typed all_constraints(model, F, S) overload already returns variable-in-set
                            # constraints (e.g. fix(...) or lower/upper bounds) when F is VariableRef, so no
                            # kwarg is needed here. The include_variable_in_set_constraints kwarg only applies
                            # to the untyped all_constraints(model) overload and will throw if passed here.
                            for (F, S) in JuMP.list_of_constraint_types(model)
                                for c in JuMP.all_constraints(model, F, S)
                                    st = MOI.get(model, MOI.ConstraintConflictStatus(), c)
                                    if st == MOI.IN_CONFLICT
                                        nm = JuMP.name(c)
                                        label = isempty(nm) ? "<unnamed>" : nm
                                        # Also write the constraint object so unnamed constraints remain interpretable
                                        println(io, label, " :: ", c)
                                    end
                                end
                            end
                        end
                        println("IIS written to $(iis_path)")
                    else
                        println("The solver did not return a conflict set.")
                    end
                end
            end
        end
        
        @warn("The termination status of the optimization was "*string(results["termination_status"])*". Returning the failed model without further processing.")
    end
        
    return results, TerminationStatus;
end


function RestrictLinePowerFlow(Multinode_Inputs, REoptInputs_Combined, pm, m, line, REoptTimeSteps, LineInfo, data_eng; Grid_Outage=false, Off_Grid=false, Switches_Open=false, Prevent_Export=false, Substation_Export_Limit=1E10, Substation_Import_Limit=1E10, ResilienceSimulator = false, ResilienceEventLength_Timesteps = 0, phases_for_each_line=nothing)
    # Function used for restricting power flow for grid outages, times when switches are opened, and substation import and export limits
    
    line = lowercase(line)

    # Save the REopt Inputs for the site not to a variable
    FacilityMeterNode_REoptInputs = ""
    for p in REoptInputs_Combined
        if string(p.s.site.node) == p.s.settings.facilitymeter_node
            FacilityMeterNode_REoptInputs = p        
        end
    end

    # Save to a variable the timesteps that the power models distribution model is applied to
    if ResilienceSimulator == false
        PMDTimeSteps_InREoptTimes = Multinode_Inputs.PMD_time_steps
        PMDTimeSteps_Indeces = collect(1:length(PMDTimeSteps_InREoptTimes))
    elseif ResilienceSimulator == true
        PMDTimeSteps_InREoptTimes = collect(1:ResilienceEventLength_Timesteps)
        PMDTimeSteps_Indeces = collect(1:ResilienceEventLength_Timesteps)
    end

    i = LineInfo[line]["index"]
        # Based off of code in line 470 of PMD's src>core>constraint_template
        timestep = 1 # collect the network configuration information from timestep 1, which assumes that the network is not changing (fair to assume with the REopt integration)
        branch = PowerModelsDistribution.ref(pm, timestep, :branch, i)
        f_bus = branch["f_bus"]
        t_bus = branch["t_bus"]
        f_connections = branch["f_connections"]
        t_connections = branch["t_connections"]
        f_idx = (i, f_bus, t_bus)
        t_idx = (i, t_bus, f_bus)

    if phases_for_each_line === nothing
        phases_for_each_line = create_dictionary_of_phases_for_each_line(data_eng)
    end
    
    if Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD    
        time_steps_without_PMD = setdiff(REoptTimeSteps, Multinode_Inputs.PMD_time_steps)
    else
        time_steps_without_PMD = 0
    end

    # Precompute O(1) lookups for PMD timestep index and simple power balance timestep index
    pmd_index_of = Dict(t => i for (i, t) in enumerate(PMDTimeSteps_InREoptTimes))
    simple_pb_index_of = isa(time_steps_without_PMD, AbstractVector) ?
        Dict(t => i for (i, t) in enumerate(time_steps_without_PMD)) :
        Dict{Int,Int}()

    for timestep in REoptTimeSteps
            
        if haskey(pmd_index_of, timestep)
            # Based off of code in line 274 of PMD's src>core>constraints
            PMD_time_step = pmd_index_of[timestep]
            
            p_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :p, f_idx)[c] for c in f_connections]
            p_to = [PowerModelsDistribution.var(pm, PMD_time_step, :p, t_idx)[c] for c in t_connections]
            
            if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                q_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :q, f_idx)[c] for c in f_connections]
                q_to = [PowerModelsDistribution.var(pm, PMD_time_step, :q, t_idx)[c] for c in t_connections]
            end
        elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
            # redefine the timestep variable to be correlated with the timestep variable in the simple power balance model
            timestep_for_simple_power_balance_model = simple_pb_index_of[timestep]
        end

        if Prevent_Export == true
            # If the timesteps are part of the PMD model, then apply the constraints to the lines in PMD. The vectors are indexed by position
            if haskey(pmd_index_of, timestep)
                JuMP.@constraint(m, [k in eachindex(p_fr)], p_fr[k] >= 0)
                if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                    JuMP.@constraint(m, [k in eachindex(q_fr)], q_fr[k] >= -Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar) # no restrictions on reactive power
                end
            elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
                for phase in phases_for_each_line[line]
                    @constraint(m, m[:dvPline][lowercase(Multinode_Inputs.substation_line), phase, timestep_for_simple_power_balance_model] .>= 0)
                end
            else
                @constraint(m, sum(m[Symbol("dvProductionToGrid_"*Multinode_Inputs.facilitymeter_node)]["PV", u, timestep] for u in FacilityMeterNode_REoptInputs.export_bins_by_tech["PV"]) == 0)
            end
        end

        # The substation export and import limits apply to the total power flow through the line (the sum of the phases)
        if Substation_Export_Limit != ""
            if haskey(pmd_index_of, timestep)
                JuMP.@constraint(m, sum(p_fr) >= -Substation_Export_Limit) 
                if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                    JuMP.@constraint(m, [k in eachindex(q_fr)], q_fr[k] >= -Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar)
                end
            elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
                @constraint(m, sum(m[:dvPline][lowercase(Multinode_Inputs.substation_line), phase, timestep_for_simple_power_balance_model] for phase in phases_for_each_line[line]) >= -Substation_Export_Limit)
            else
                @constraint(m, sum(m[Symbol("dvProductionToGrid_"*Multinode_Inputs.facilitymeter_node)]["PV", u, timestep] for u in FacilityMeterNode_REoptInputs.export_bins_by_tech["PV"]) <= Substation_Export_Limit)
            end
        end

        if isfinite(Substation_Import_Limit)
            if haskey(pmd_index_of, timestep)
                JuMP.@constraint(m, sum(p_fr) <= Substation_Import_Limit)
                if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                    JuMP.@constraint(m, [k in eachindex(q_fr)], q_fr[k] <= Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar)
                end
            elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
                @constraint(m, sum(m[:dvPline][lowercase(Multinode_Inputs.substation_line), phase, timestep_for_simple_power_balance_model] for phase in phases_for_each_line[line]) <= Substation_Import_Limit)
            else
                @constraint(m, sum(m[Symbol("dvGridPurchase_"*Multinode_Inputs.facilitymeter_node)][timestep, tier] for tier in 1:FacilityMeterNode_REoptInputs.s.electric_tariff.n_energy_tiers) <= Substation_Import_Limit)
            end
        end
 
        if Off_Grid == true || Grid_Outage == true || Switches_Open==true
            # Restrict all power flow
            if haskey(pmd_index_of, timestep)
                JuMP.@constraint(m, [k in eachindex(p_fr)], p_fr[k] == 0)  # The _fr and _to variables are just indicating power flow in either direction on the line. In PMD, there is a constraint that requires  p_to = -p_fr 
                JuMP.@constraint(m, [k in eachindex(p_to)], p_to[k] == 0)  # TODO test removing the "fr" constraints here in order to reduce the # of constraints in the model
                if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                    if Multinode_Inputs.number_of_phases == 1                
                        JuMP.@constraint(m, [k in eachindex(q_fr)], q_fr[k] == 0.0)
                        JuMP.@constraint(m, [k in eachindex(q_to)], q_to[k] == 0.0)
                    else
                        # Add small amount of reactive power support for multi-phase systems
                        JuMP.@constraint(m, [k in eachindex(q_fr)], -Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar <= q_fr[k] <= Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar) 
                        JuMP.@constraint(m, [k in eachindex(q_to)], -Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar <= q_to[k] <= Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar) # no restrictions on reactive power
                    end
                end
            elseif Multinode_Inputs.apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
                for phase in phases_for_each_line[line]
                    @constraint(m, m[:dvPline][line, phase, timestep_for_simple_power_balance_model] .== 0)
                end               
            elseif Switches_Open==false
                @constraint(m, sum(m[Symbol("dvGridPurchase_"*Multinode_Inputs.facilitymeter_node)][timestep, tier] for tier in 1:FacilityMeterNode_REoptInputs.s.electric_tariff.n_energy_tiers) == 0)
                @constraint(m, sum(m[Symbol("dvProductionToGrid_"*Multinode_Inputs.facilitymeter_node)]["PV", u, timestep] for u in FacilityMeterNode_REoptInputs.export_bins_by_tech["PV"]) == 0)
            end
        end
    end
end


function GenerateREoptNodesList(Multinode_Inputs)
    REopt_nodes = []
    for i in Multinode_Inputs.REopt_inputs_list
        if string(i["Site"]["node"]) != Multinode_Inputs.facilitymeter_node
            push!(REopt_nodes, i["Site"]["node"])
        end
    end
    return REopt_nodes
end


# Function to check for errors in the data inputs for the model
function RunDataChecks(Multinode_Inputs,  REopt_dictionary)

    ps = REopt_dictionary

    for p in ps
        node_temp = p.s.site.node

        for phase in p.s.settings.phase_numbers
            if !(phase in [1,2,3])
                throw(@error("Phase $(phase) for node $(node_temp) is invalid"))
            end
            if length(findall(x -> x==phase, p.s.settings.phase_numbers)) > 1
                throw(@error("Phase $(phase) can't be listed more than once for node $(node_temp)"))
            end
        end

        # Check the phase balancing approach of the node (this throws an error if the approach is not valid)
        PhaseBalancingApproachForNode(Multinode_Inputs, p)

        if p.s.settings.facilitymeter_node != Multinode_Inputs.facilitymeter_node
            throw(@error("The facilitymeter_node input for each REopt node must equal the facilitymeter_node defined in the multinode settings, which is $(Multinode_Inputs.facilitymeter_node)"))
        end

        if p.s.settings.time_steps_per_hour != Multinode_Inputs.time_steps_per_hour
            throw(@error("The time steps per hour for each REopt node must match the time steps per hour defined in the multinode settings dictionary"))
        end

        possible_critical_load_method_entries = ["Fraction", "TimeSeries", "N/A"]
        if !(Multinode_Inputs.critical_load_method in possible_critical_load_method_entries)
            throw(@error("The input for critical_load_method is not valid"))
        end

        # Checking that critical loads are defined, if running a resilience model and/or the outage simulator
        if Multinode_Inputs.run_resilience_simulator || !isempty(GridOutageTimeStepsFromResilienceScenarios(Multinode_Inputs.resilience_scenarios))

            if Multinode_Inputs.critical_load_method == "Fraction"
                if string(p.s.site.node) ∉ keys(Multinode_Inputs.critical_load_fraction)
                    if sum(p.s.electric_load.loads_kw) > 0
                        throw(@error("The REopt node $(node_temp) does not have an assigned critical load fraction in the critical_load_fraction input dictionary"))
                    end
                end
            end

            if Multinode_Inputs.critical_load_method == "TimeSeries"
                if string(p.s.site.node) ∉ keys(Multinode_Inputs.critical_load_timeseries)
                    if sum(p.s.electric_load.loads_kw) > 0
                        throw(@error("The REopt node $(node_temp) does not have an assigned critical load timeseries profile in the critical_load_timeseries input dictionary"))
                    end
                end
            end

        end  
        
        if Int(length(p.s.electric_load.loads_kw)) != Int(8760 * Multinode_Inputs.time_steps_per_hour)
            throw(@error("At REopt node $(node_temp), the length of the electric loads vector does not correlate with the time steps per hour defined in the Multinode_Inputs dictionary"))
        end
    end
    
    if Multinode_Inputs.number_of_phases ∉ [1,2,3]
        throw(@error("The number_of_phases input must be 1, 2, or 3"))
    end

    if Multinode_Inputs.multinode_type ∉ ["CommunityDistrict", "BehindTheMeter", "Offgrid"]
        throw(@error("An invalid multinode type was provided in the inputs. The options are \"BehindTheMeter\", \"CommunityDistrict\", and \"Offgrid\"."))
    end

    if (Multinode_Inputs.multinode_type == "Offgrid") && (Multinode_Inputs.run_BAU_case == true)
        throw(@error("The BAU case cannot be run for an off-grid model because an off-grid model cannot solve without on-site generation."))
    end
    
    if Multinode_Inputs.multinode_type == "CommunityDistrict"
        @warn("For the community district multinode type, the electricity tariff for the facility meter node should be 0")
    end

    # The facility meter node needs PV defined (it can have a size of zero) because the export through the facility meter is modeled using the PV export variables
    for p in ps
        if string(p.s.site.node) == Multinode_Inputs.facilitymeter_node
            if !("PV" in p.techs.all) || !haskey(p.export_bins_by_tech, "PV")
                throw(@error("The facility meter node, $(p.s.site.node), must have a PV defined in its REopt inputs (and a net metering or wholesale rate so that export bins exist), because the export through the facility meter is modeled using the PV export variables. The PV can have a maximum size of zero."))
            end
        end
    end

    # The outage simulator needs a critical load method to define the critical loads
    if Multinode_Inputs.run_resilience_simulator && (Multinode_Inputs.critical_load_method == "N/A")
        throw(@error("The outage simulator requires the critical_load_method to be \"Fraction\" or \"TimeSeries\" (it cannot be \"N/A\")"))
    end

    if Multinode_Inputs.critical_load_method == "Fraction"
        for x in values(Multinode_Inputs.critical_load_fraction)
            if x < 0
                throw(@error("The critical_load_fraction values cannot be negative"))
            end
            if x >= 5.0
                throw(@error("The critical_load_fraction load fraction should be entered as a fraction, not a percent. The model currently limits the critical_load_fraction to 5.0 (or 500%) to reduce the possibility of user error. "))
            end
        end
    end

    TotalNumberOfTimeSteps = Int(8760 * Multinode_Inputs.time_steps_per_hour)
    for (scenario_name, scenario) in Multinode_Inputs.resilience_scenarios
        # These resilience inputs checks were generated with the assistance of AI.
        if !(scenario isa AbstractDict)
            throw(@error("The resilience scenario \"$(scenario_name)\" must be a dictionary."))
        end
        if get(scenario, "substation_outage", false) == true
            if !haskey(scenario, "applicable_timesteps_in_optimization") || isempty(scenario["applicable_timesteps_in_optimization"])
                throw(@error("The resilience scenario \"$(scenario_name)\" has a substation_outage, so it needs the key \"applicable_timesteps_in_optimization\" with the time steps of the outage."))
            end
            scenario_timesteps = FlattenTimeSteps(scenario["applicable_timesteps_in_optimization"])
            if minimum(scenario_timesteps) < 1 || maximum(scenario_timesteps) > TotalNumberOfTimeSteps
                throw(@error("In the resilience scenario \"$(scenario_name)\", the applicable_timesteps_in_optimization must be between 1 and the total number of time steps, which is $(TotalNumberOfTimeSteps)"))
            end
        end
        if Multinode_Inputs.run_resilience_simulator
            if !haskey(scenario, "durations_to_evaluate_in_resilience_simulator_timesteps") || isempty(scenario["durations_to_evaluate_in_resilience_simulator_timesteps"])
                throw(@error("The resilience scenario \"$(scenario_name)\" needs the key \"durations_to_evaluate_in_resilience_simulator_timesteps\" because run_resilience_simulator is true."))
            end
        end
    end
    
    if Multinode_Inputs.substation_export_limit < 0
        throw(@error("The substation_export_limit input cannot be negative."))
    end

    if Multinode_Inputs.substation_import_limit < 0
        throw(@error("The substation_import_limit input cannot be negative."))
    end

    if (Multinode_Inputs.allow_dropped_load) && (Multinode_Inputs.number_of_phases != 1)
        throw(@error("When modeling a multi-phase system, allowing dropped load in the outage simulator is not allowed. Please set the allow_dropped_load input to false."))
    end

    # Checks for allowing line flow constraint violations
    if Multinode_Inputs.allow_line_flow_constraint_violations
        if Multinode_Inputs.model_line_upgrades
            throw(@error("The model_line_upgrades and allow_line_flow_constraint_violations inputs can't both be true. Please set one of them to false."))
        end
        if Multinode_Inputs.allowed_line_flow_fraction_increase < 0
            throw(@error("The allowed_line_flow_fraction_increase input cannot be negative."))
        end
        if Multinode_Inputs.line_flow_violation_cost < 0
            throw(@error("The line_flow_violation_cost input cannot be negative."))
        end
    end

    # Checks for allowing transformer power violations
    if Multinode_Inputs.allow_transformer_power_violation
        if Multinode_Inputs.model_transformer_upgrades
            throw(@error("The model_transformer_upgrades and allow_transformer_power_violation inputs can't both be true. Please set one of them to false."))
        end
        if Multinode_Inputs.transformer_power_variation_allowance_fraction < 0
            throw(@error("The transformer_power_variation_allowance_fraction input cannot be negative."))
        end
        if Multinode_Inputs.cost_per_transformer_power_violation < 0
            throw(@error("The cost_per_transformer_power_violation input cannot be negative."))
        end
    end

    # Currently the simple power balance model does not work with outages and multiphase systems, so an error is caused if the user runs a multi-phase model where the outages do not occur during PMD timesteps
    if Multinode_Inputs.number_of_phases != 1
        for timestep in GridOutageTimeStepsFromResilienceScenarios(Multinode_Inputs.resilience_scenarios)
            if !(timestep in Multinode_Inputs.PMD_time_steps)
                throw(@error("For multi-phase systems, all outages must be modeled during times steps modeled with PowerModelsDistribution (PMD)."))
            end
        end
    end

    # Check for internal loops
    if Multinode_Inputs.PMD_network_input isa AbstractDict
        data_eng = deepcopy(Multinode_Inputs.PMD_network_input) # The network input can be a dictionary that was already parsed
    else
        data_eng = PowerModelsDistribution.parse_file(Multinode_Inputs.PMD_network_input) # The bounds are removed below (and the current limits of the lines are needed for the line upgrade options)
    end

    PowerModelsDistribution.remove_all_bounds!(data_eng; exclude = ["cm_ub","sm_ub","energy_ub"]) # Note: voltage bounds are manually applied later

    # Check that each REopt node is a bus in the network (with the same capitalization)
    CheckThatREoptNodesAreBusses(Multinode_Inputs, data_eng)

    # Check the line upgrade options
    if Multinode_Inputs.model_line_upgrades
        CheckLineUpgradeOptions(Multinode_Inputs, data_eng)
    end

    # Check the transformer upgrade options
    if Multinode_Inputs.model_transformer_upgrades
        CheckTransformerUpgradeOptions(Multinode_Inputs, data_eng)
    end

    # Check the de-energized lines of the resilience scenarios
    CheckDeenergizedLines(Multinode_Inputs, data_eng)

    # Check the de-energized generation and storage assets of the resilience scenarios
    CheckDeenergizedGenerationAndStorage(Multinode_Inputs)

    # The substation line is used to link the facility meter node to the network, so it must be a line in the network (the names of the lines are lowercase)
    if !(lowercase(Multinode_Inputs.substation_line) in lowercase.(string.(keys(data_eng["line"]))))
        throw(@error("The substation_line, \"$(Multinode_Inputs.substation_line)\", is not a line in the PMD network. The lines in the network are: $(sort(string.(collect(keys(data_eng["line"])))))"))
    end

    has_loops, loop_edges = REopt.detect_network_loops(data_eng)
    has_islands, islanded_buses, island_groups = REopt.detect_islanded_buses(data_eng, Multinode_Inputs.substation_node)

    if has_loops
        @warn("The distribution system has the following loops: $(loop_edges)")
    end
    if has_islands
        @warn("The following islands are present in the distribution system: $(island_groups)")
    end

    # ----- Beginning of additional data checks generated by AI
    if Multinode_Inputs.time_steps_per_hour <= 0
        throw(@error("The time_steps_per_hour input must be defined in the multinode settings, and it must be greater than zero"))
    end

    # The PMD_time_steps are REopt time steps, so they need to be unique integers within the length of the year
    number_of_time_steps_in_year = Int(8760 * Multinode_Inputs.time_steps_per_hour)
    if !all(t -> t isa Integer, Multinode_Inputs.PMD_time_steps)
        throw(@error("The PMD_time_steps input must be a vector of integers, for example collect(1:24) (and not [1:24], which is a vector that contains a range)"))
    end
    if !all(t -> 1 <= t <= number_of_time_steps_in_year, Multinode_Inputs.PMD_time_steps)
        throw(@error("The PMD_time_steps must be between 1 and the number of time steps in the year, which is $(number_of_time_steps_in_year)"))
    end
    if length(unique(Multinode_Inputs.PMD_time_steps)) != length(Multinode_Inputs.PMD_time_steps)
        throw(@error("The PMD_time_steps input can't list the same time step more than once"))
    end
    # ----- End of additional data checks generated by AI

end

