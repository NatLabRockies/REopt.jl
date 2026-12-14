# REopt®, Copyright (c) Alliance for Sustainable Energy, LLC. See also https://github.com/NREL/REopt.jl/blob/master/LICENSE.

function run_resilience_simulator(resilience_scenario, DataDictionaryForEachNode, REopt_dictionary, Multinode_Inputs, TimeStamp, LineInfo_PMD, line_upgrade_options_each_line, line_upgrade_results, REopt_inputs_combined; transformer_upgrade_results = "N/A")
    
    resilience_Results = Dict([])
    resilience_simulator_time_start = now()
    resilience_simulator_results_for_plotting = Dict([])
    resilience_survival_results_dictionary = Dict([])
    resilience_start_timesteps_dictionary = Dict([])
    m_resiliencesimulator_dictionary = Dict([])
    
    single_model_resilience_simulator = "empty"
    for resilienceLength in resilience_scenario["durations_to_evaluate_in_resilience_simulator_timesteps"]
        pm, resilienceLength_TimeSteps_Input, SuccessfullySolved, TimeStepsNotSolved, RunNumber, PercentOfresiliencesSurvived, single_model_resilience_simulator, resilience_survival_results, resilience_start_timesteps, dropped_load_results_summary, resilience_data_for_plotting = Multinode_ResilienceSimulator(resilience_scenario,DataDictionaryForEachNode, 
                                                                                                                                                                                                    REopt_dictionary, 
                                                                                                                                                                                                    Multinode_Inputs, 
                                                                                                                                                                                                    TimeStamp,
                                                                                                                                                                                                    line_upgrade_options_each_line,
                                                                                                                                                                                                    line_upgrade_results, 
                                                                                                                                                                                                    REopt_inputs_combined;
                                                                                                                                                                                                    LineInfo_PMD = LineInfo_PMD,
                                                                                                                                                                                                    transformer_upgrade_results = transformer_upgrade_results,
                                                                                                                                                                                                    NumberOfresiliencesToTest = Multinode_Inputs.number_of_resilience_events_to_simulate, 
                                                                                                                                                                                                    resilienceLength_TimeSteps_Input = resilienceLength)
        resilience_Results["$(resilienceLength_TimeSteps_Input)_timesteps_resilience"] = Dict(["PercentSurvived" => PercentOfresiliencesSurvived, 
                                                                             "NumberOfRuns" => RunNumber,
                                                                             "pm" => pm,
                                                                             "time_steps_not_solved" => TimeStepsNotSolved,  
                                                                             "NumberOfResilienceEventsSurvived" => SuccessfullySolved, 
                                                                             "resilience_survival_results_each_timestep" => resilience_survival_results,
                                                                             "resilience_start_timesteps" => resilience_start_timesteps,
                                                                             "dropped_load_results" => dropped_load_results_summary ])
        
        if Multinode_Inputs.generate_dictionary_for_plotting
            
            additional_resilience_results_for_plotting = Dict(["resilience_survival_results" => resilience_survival_results, 
                                                           "resilience_start_timesteps_checked" => resilience_start_timesteps, 
                                                           "TimeStamp"=>TimeStamp, 
                                                           "resilienceLength_TimeSteps_Input"=>resilienceLength_TimeSteps_Input])
            
            merge!(resilience_data_for_plotting, additional_resilience_results_for_plotting)
            resilience_simulator_results_for_plotting[resilienceLength_TimeSteps_Input] = resilience_data_for_plotting
        end

        resilience_survival_results_dictionary[resilienceLength] = resilience_survival_results
        resilience_start_timesteps_dictionary[resilienceLength] = resilience_start_timesteps

    end
    resilience_simulator_time_milliseconds, resilience_simulator_time_minutes = CalculateComputationTime(resilience_simulator_time_start)
    return resilience_Results, single_model_resilience_simulator, resilience_simulator_time_minutes, resilience_simulator_results_for_plotting, resilience_survival_results_dictionary, resilience_start_timesteps_dictionary
end


function Multinode_ResilienceSimulator(resilience_scenario,DataDictionaryForEachNode, REopt_dictionary, Multinode_Inputs, TimeStamp, line_upgrade_options_each_line, line_upgrade_results, REopt_inputs_combined;
                                   NumberOfresiliencesToTest = 15, resilienceLength_TimeSteps_Input = 1, LineInfo_PMD="", transformer_upgrade_results="N/A")
    # This function runs the resilience simulator for a particular resilience length
    
    # Initialize variables prior to running the simulator:
    NodeList = string.(GenerateREoptNodesList(Multinode_Inputs))
    #NodesWithPV = DetermineNodesWithPV(DataDictionaryForEachNode, NodeList)
    m_resiliencesimulator = ""
    RunNumber = 0
    resilienceSimulator_LineFromSubstationToFacilityMeter, RunNumber, resilience_start_timesteps_checked = PrepareInputsForresilienceSimulator(Multinode_Inputs, resilienceLength_TimeSteps_Input, NumberOfresiliencesToTest)
    RunsTested = 0
    resilience_survival_results = -1 * ones(RunNumber)
    SuccessfullySolved = 0
    TimeStepsNotSolved = []
    resilience_data_for_plotting = Dict([])
    pm = ""
    data_math_mn = ""

    if Multinode_Inputs.allow_dropped_load
        dropped_load_results = Array{Any}(undef, RunNumber)
        dropped_load_results_summary = ""
    else
        dropped_load_results_summary = "N/A"
    end

    # Cache PMD information across resilience iterations (because the network, REopt node generator mapping, and phase mapping are the same for all of the resiliences)
    cached_pmd_info = nothing

    if !resilienceSimulatorSolverSupportsIndicatorConstraints(Multinode_Inputs)
        @warn "The battery may charge and discharge at the same time in the resilience simulator because the solver is not compatible with indicator constraints."
    end

    for x in 1:RunNumber
        print("\n resilience Simulation Run # "*string(x)*"  of  "*string(RunNumber)*" runs")
        RunsTested = RunsTested + 1
        i = resilience_start_timesteps_checked[x]
        TotalTimeSteps = 8760*Multinode_Inputs.time_steps_per_hour   
        time_results = Dict()
        if Multinode_Inputs.model_type == "PowerModelsDistribution"
            m_resiliencesimulator = "" # empty the m_resiliencesimulator variable
            pm, data_math_mn, data_eng = Create_PMD_Model_For_REopt_Integration(Multinode_Inputs, resilienceLength_TimeSteps_Input, time_results; combined_REopt_inputs = REopt_inputs_combined, resilience_simulator = true)
            m_resiliencesimulator = pm.model # TODO: Confirm that when make changes to pm.model again in the function, that that version of pm.model has the additional constraints defined below for m_resiliencesimulator
        #elseif
            # Add other options if additional model_types are added
        else
            throw(@error("And invalid model_type was provided."))
        end
        
        for n in NodeList
            TimeSteps = resilienceLength_TimeSteps_Input
            AddVariablesresilienceSimulator(Multinode_Inputs, pm.model, TimeSteps, DataDictionaryForEachNode, n)           
            AddConstraintsresilienceSimulator(Multinode_Inputs, pm.model, TimeSteps, DataDictionaryForEachNode, resilienceLength_TimeSteps_Input, n, i)
        end 

        if "deenergized_energy_generation_and_storage" in keys(resilience_scenario)
            AddConstraintsForDeenergizedGenerationAndStorage(pm.model, resilience_scenario, NodeList, resilienceLength_TimeSteps_Input)
        end
                
        if Multinode_Inputs.model_type == "PowerModelsDistribution"
            if cached_pmd_info === nothing
                REopt_nodes_for_cache = REopt.GenerateREoptNodesList(Multinode_Inputs)
                cached_pmd_info = generate_PMD_information(Multinode_Inputs, REopt_nodes_for_cache, REopt_inputs_combined, data_math_mn)
            end
            Connect_To_PMD_Model(resilience_scenario, pm, Multinode_Inputs, data_math_mn, resilienceLength_TimeSteps_Input, LineInfo_PMD, REopt_inputs_combined; cached_pmd_info=cached_pmd_info)
            transformer_rating_overrides = Multinode_Inputs.model_transformer_upgrades ? TransformerRatingOverridesFromUpgradeResults(transformer_upgrade_results) : Dict{String, Any}() # The transformer ratings that were chosen by the main optimization
            AddTransformerPowerLimitsToPMDTimesteps(pm, data_eng, data_math_mn; rating_per_phase_kw_override = transformer_rating_overrides)
            AddSwitchPositionsToResilienceSimulator(pm, Multinode_Inputs, resilience_scenario, REopt_inputs_combined, LineInfo_PMD, data_eng, resilienceLength_TimeSteps_Input)
            AddSubstationLimitsToResilienceSimulator(pm, Multinode_Inputs, resilience_scenario, REopt_inputs_combined, LineInfo_PMD, data_eng, resilienceLength_TimeSteps_Input)
            
            if "deenergized_lines" in keys(resilience_scenario)
                AddConstraintsForDeenergizedLines(pm, Multinode_Inputs, resilience_scenario, REopt_inputs_combined, LineInfo_PMD, data_eng, resilienceLength_TimeSteps_Input)
            end            
            
            if "deenergized_transformers" in keys(resilience_scenario)
                AddConstraintsForDeenergizedTransformers(pm, Multinode_Inputs, resilience_scenario, data_eng, resilienceLength_TimeSteps_Input)
            end
            
            if Multinode_Inputs.allow_line_flow_constraint_violations
                # The line flow violations are not allowed in the resilience simulator, so the flow of the lines is limited to the rating of the lines
                AddLineRatingConstraintsToPMDTimesteps(pm, LineInfo_PMD, resilienceLength_TimeSteps_Input)
            end
        end

        if Multinode_Inputs.model_line_upgrades
            AddConstraintsFromLineUpgrades(pm, resilienceLength_TimeSteps_Input, LineInfo_PMD, line_upgrade_options_each_line, line_upgrade_results)
        end


        if !(Multinode_Inputs.allow_dropped_load)
            @objective(pm.model, FEASIBILITY_SENSE, 0)
        elseif Multinode_Inputs.allow_dropped_load
            # If allowing dropped load, the objective is to maximize the non-dropped load (weighted by the size of the load)
            @objective(pm.model, Max, sum(DataDictionaryForEachNode[n]["loads_kw"][i + ts - 1] * pm.model[Symbol("dvLoadMetMultiplier_"*n)][ts] for n in NodeList, ts in 1:resilienceLength_TimeSteps_Input))
        else
            throw(@error("The input for allow_dropped_load is invalid. It must be true or false."))
        end

        PrepareOptimizer(pm, Multinode_Inputs)
        results = PowerModelsDistribution.optimize_model!(pm) 
        TerminationStatus = string(results["termination_status"])
                
        resilience_survival_results[x], SuccessfullySolved, TimeStepsNotSolved = InterpretResult(TimeStepsNotSolved, TerminationStatus, SuccessfullySolved, Multinode_Inputs, x, i, pm.model, DataDictionaryForEachNode, resilienceLength_TimeSteps_Input, TimeStamp, TotalTimeSteps, NodeList)
        print("\n The result from run #"*string(RunsTested)*" is: "*TerminationStatus*". resiliences survived so far: "*string(SuccessfullySolved)*", resiliences tested so far: "*string(RunsTested))
               
        if Multinode_Inputs.generate_dictionary_for_plotting && (SuccessfullySolved <= Multinode_Inputs.number_of_plots_from_resilience_simulator)
            temp_dict = Dict([])
            temp_dict["model"] = pm.model
            temp_dict["x"] = x
            temp_dict["i"] = i
            temp_dict["TotalTimeSteps"] = TotalTimeSteps
            temp_dict["NodeList"] = NodeList
            resilience_data_for_plotting[SuccessfullySolved] = deepcopy(temp_dict)
        end

        if Multinode_Inputs.allow_dropped_load && (TerminationStatus == "OPTIMAL")
            dropped_load_results[x] = ProcessDroppedLoadResults(Multinode_Inputs, pm.model, i, DataDictionaryForEachNode, resilienceLength_TimeSteps_Input, NodeList, RunsTested)
        elseif Multinode_Inputs.allow_dropped_load && (TerminationStatus != "OPTIMAL")
            dropped_load_results[x] = Dict(["load_met_fraction" => 0.0, "Solved"=> "no"])
        end
    
    end

    PercentOfresiliencesSurvived = DisplayResultsSummary(SuccessfullySolved, RunNumber, resilienceLength_TimeSteps_Input)
    
    if Multinode_Inputs.allow_dropped_load
        dropped_load_results_summary = SummarizeDroppedLoadResults(Multinode_Inputs, dropped_load_results)
    end
        
    return pm, resilienceLength_TimeSteps_Input, SuccessfullySolved, TimeStepsNotSolved, RunNumber, PercentOfresiliencesSurvived, m_resiliencesimulator, resilience_survival_results, resilience_start_timesteps_checked, dropped_load_results_summary, resilience_data_for_plotting
end 


function ProcessDroppedLoadResults(Multinode_Inputs, model, i, DataDictionaryForEachNode, resilienceLength_TimeSteps_Input, NodeList, RunsTested)

    dropped_load_dictionary = Dict([])

    load_met_multiplier_results = Dict([])
    for n in NodeList
        load_met_multiplier_results[n] = value.(model[Symbol("dvLoadMetMultiplier_"*n)])
    end

    total_load = zeros(resilienceLength_TimeSteps_Input)
    load_met = zeros(resilienceLength_TimeSteps_Input)

    for ts in collect(1:resilienceLength_TimeSteps_Input)
        total_load[ts] = sum((DataDictionaryForEachNode[n]["loads_kw"][i:(i+resilienceLength_TimeSteps_Input-1)])[ts] for n in NodeList)
        load_met[ts] = sum( (value.(model[Symbol("dvLoadMetMultiplier_"*n)][ts]) * (DataDictionaryForEachNode[n]["loads_kw"][i:(i+resilienceLength_TimeSteps_Input-1)])[ts]) for n in NodeList)
    end

    total_load_summed = sum(total_load)
    load_met_summed = sum(load_met)
    load_met_fraction = round((load_met_summed/total_load_summed), digits=4) 

    dropped_load_dictionary = Dict(["RunNumber" => RunsTested,
                                    "solved" => "yes", 
                                    "total_load_summed"=> total_load_summed, 
                                    "load_met_summed"=>load_met_summed, 
                                    "load_met_fraction"=> load_met_fraction, 
                                    "load_met_multiplier_results"=>load_met_multiplier_results])

    return dropped_load_dictionary
end


function SummarizeDroppedLoadResults(Multinode_Inputs, dropped_load_results)

    load_met_fraction_list = []
    minimum_value = "N/A"
    average_value = "N/A"
    maximum_value = "N/A"
    
    for i in collect(1:length(dropped_load_results))
        push!(load_met_fraction_list, dropped_load_results[i]["load_met_fraction"])
    end
    if Multinode_Inputs.display_information_during_modeling_run
        print("\n The load met fraction list is: ")
        print(load_met_fraction_list)
    end

    minimum_value = minimum(load_met_fraction_list)
    average_value = mean(load_met_fraction_list)
    maximum_value = maximum(load_met_fraction_list)

    summary = Dict(["minimum_load_met_fraction" => minimum_value, 
                    "average_load_met_fraction" => average_value,
                    "maximum_load_met_fraction" => maximum_value, 
                    "results_by_resilience_simulation" => dropped_load_results])

    return summary
end


function resilienceSimulatorSolverSupportsIndicatorConstraints(Multinode_Inputs)
    # Note: This function was generated with the assistance of AI.
    return string(Multinode_Inputs.optimizer) in ["Xpress.Optimizer", "Gurobi.Optimizer"]
end


function AddVariablesresilienceSimulator(Multinode_Inputs, m_resiliencesimulator, TimeSteps, DataDictionaryForEachNode, n)

    Batterykw = DataDictionaryForEachNode[n]["Battery_kw"]
    
    dv = "dvPVToLoad_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0.0)
    dv = "dvBatToLoad_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0.0)
    dv = "dvBatToLoadWithEfficiency_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0.0)
    dv = "dvGenToLoad_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0.0)

    dv = "dvPVToBat_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0.0, upper_bound = Batterykw)

    dv = "dvGridToBat_"*n 
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0, upper_bound = Batterykw)
    dv = "dvGridToLoad_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0)
    dv = "dvGridPurchase_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0)    
    
    dv = "FuelUsage_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0)
    dv = "TotalFuelUsage_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, base_name = dv, lower_bound = 0)
    
    dv = "BatteryCharge_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv) 
    dv = "SumOfBatFlows_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv)

    # Binary used to prevent battery from charging and discharging at the same time. It is only needed for solvers that support indicator constraints.
    if resilienceSimulatorSolverSupportsIndicatorConstraints(Multinode_Inputs)
        dv = "Binary_"*n
        m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, Bin)
    end

    dv = "TotalExport_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name=dv) 
    
    dv = "dvPVToGrid_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0)
    dv = "dvBatToGrid_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0)
    dv = "dvBatToGridWithEfficiency_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0) 
    dv = "dvGenToGrid_"*n
    m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv, lower_bound = 0)

    if Multinode_Inputs.allow_dropped_load
        dv = "dvLoadMetMultiplier_"*n
        m_resiliencesimulator[Symbol(dv)] = @variable(m_resiliencesimulator, [1:TimeSteps], base_name = dv) #, lower_bound = 0, upper_bound = 1)
    end

end


function AddConstraintsresilienceSimulator(Multinode_Inputs, m_resiliencesimulator, TimeSteps, DataDictionaryForEachNode, resilienceLength_TimeSteps_Input, n, i)

    time_steps_per_hour = Multinode_Inputs.time_steps_per_hour

    GenPowerRating = DataDictionaryForEachNode[n]["GeneratorSize"]  
    GalPerkwh = Multinode_Inputs.resilience_simulator_generator_gallons_per_kwh 
    
    # The resilience begins at the start of time step i, so the starting charge is the charge at the end of time step i-1
    BatteryChargeStart = i > 1 ? DataDictionaryForEachNode[n]["Battery_charge_kwh"][i-1] : DataDictionaryForEachNode[n]["Battery_initial_charge_kwh"]
    Batterykw = DataDictionaryForEachNode[n]["Battery_kw"]
    Batterykwh = DataDictionaryForEachNode[n]["Battery_kwh"]
    
    BatteryChargeEfficiencyFraction = DataDictionaryForEachNode[n]["battery_charge_efficiency"]
    BatteryDischargeEfficiencyFraction = DataDictionaryForEachNode[n]["battery_discharge_efficiency"]
        
    PVProductionProfile = DataDictionaryForEachNode[n]["PVproductionprofile"]

    # Total power export:    
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], (m_resiliencesimulator[Symbol("TotalExport_"*n)] .== m_resiliencesimulator[Symbol("dvPVToGrid_"*n)][ts] + 
                                                                                            m_resiliencesimulator[Symbol("dvBatToGridWithEfficiency_"*n)][ts] + 
                                                                                            m_resiliencesimulator[Symbol("dvGenToGrid_"*n)][ts]))

    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvBatToLoadWithEfficiency_"*n)][ts] .== m_resiliencesimulator[Symbol("dvBatToLoad_"*n)][ts] * BatteryDischargeEfficiencyFraction)
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvBatToGridWithEfficiency_"*n)][ts] .== m_resiliencesimulator[Symbol("dvBatToGrid_"*n)][ts] * BatteryDischargeEfficiencyFraction)

    # Total PV power constraint:
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvPVToGrid_"*n)][ts] + 
                                                        m_resiliencesimulator[Symbol("dvPVToBat_"*n)][ts] + 
                                                        m_resiliencesimulator[Symbol("dvPVToLoad_"*n)][ts] .<= PVProductionProfile[i .+ ts .- 1] )
        
    # Grid power import to each node:           
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvGridPurchase_"*n)] .== 
                                                        m_resiliencesimulator[Symbol("dvGridToLoad_"*n)][ts] + m_resiliencesimulator[Symbol("dvGridToBat_"*n)][ts] )
    
    # Generator constraints:            
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvGenToGrid_"*n)][ts] + 
                                                        m_resiliencesimulator[Symbol("dvGenToLoad_"*n)][ts] .<= 
                                                        GenPowerRating ) 
    @constraint(m_resiliencesimulator, m_resiliencesimulator[Symbol("TotalFuelUsage_"*n)] .== sum(m_resiliencesimulator[Symbol("FuelUsage_"*n)]) )
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("FuelUsage_"*n)][ts] .== (m_resiliencesimulator[Symbol("dvGenToGrid_"*n)][ts] + m_resiliencesimulator[Symbol("dvGenToLoad_"*n)][ts])*(1/time_steps_per_hour)*GalPerkwh)
    @constraint(m_resiliencesimulator, sum(m_resiliencesimulator[Symbol("FuelUsage_"*n)]) .<= DataDictionaryForEachNode[n]["Fuel_tank_capacity_gal"] )
      
    # Battery constraints:
    @constraint(m_resiliencesimulator, m_resiliencesimulator[Symbol("BatteryCharge_"*n)][1] == BatteryChargeStart)
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]],  m_resiliencesimulator[Symbol("SumOfBatFlows_"*n)][ts] .== 
                                                        m_resiliencesimulator[Symbol("dvBatToLoad_"*n)][ts] + 
                                                        m_resiliencesimulator[Symbol("dvBatToGrid_"*n)][ts]  - 
                                                        (BatteryChargeEfficiencyFraction * (m_resiliencesimulator[Symbol("dvPVToBat_"*n)][ts] + 
                                                                                           m_resiliencesimulator[Symbol("dvGridToBat_"*n)][ts])))
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvPVToBat_"*n)][ts] + m_resiliencesimulator[Symbol("dvGridToBat_"*n)][ts] .<= Batterykw)
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("dvBatToLoad_"*n)][ts] + m_resiliencesimulator[Symbol("dvBatToGrid_"*n)][ts] .<= Batterykw)
    
    for t in 1:(TimeSteps-1)
        @constraint(m_resiliencesimulator, m_resiliencesimulator[Symbol("BatteryCharge_"*n)][t+1] ==  m_resiliencesimulator[Symbol("BatteryCharge_"*n)][t] - 
                                                                                                (((m_resiliencesimulator[Symbol("SumOfBatFlows_"*n)][t]))/time_steps_per_hour) )
    end 

    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("BatteryCharge_"*n)][ts] .<= Batterykwh )

    battery_min_charge_kwh = Multinode_Inputs.battery_min_soc_fraction_during_grid_resilience_events * Batterykwh
    @constraint(m_resiliencesimulator, [ts in [1:TimeSteps]], m_resiliencesimulator[Symbol("BatteryCharge_"*n)][ts] .>= battery_min_charge_kwh)

    # The charge at the end of the last time step must also be within the battery limits
    battery_charge_end_of_last_time_step = m_resiliencesimulator[Symbol("BatteryCharge_"*n)][TimeSteps] - m_resiliencesimulator[Symbol("SumOfBatFlows_"*n)][TimeSteps]/time_steps_per_hour
    @constraint(m_resiliencesimulator, battery_charge_end_of_last_time_step >= battery_min_charge_kwh)
    @constraint(m_resiliencesimulator, battery_charge_end_of_last_time_step <= Batterykwh)
    
    
    if resilienceSimulatorSolverSupportsIndicatorConstraints(Multinode_Inputs) # only apply the indicator constraints if using a solver that is compatible with indicator constraints
        # Use a binary to prohibit charging and discharging at the same time.
                
        binary_var      = m_resiliencesimulator[Symbol("Binary_"*n)]
        grid_to_bat_var = m_resiliencesimulator[Symbol("dvGridToBat_"*n)]
        pv_to_bat_var   = m_resiliencesimulator[Symbol("dvPVToBat_"*n)]
        bat_to_load_var = m_resiliencesimulator[Symbol("dvBatToLoad_"*n)]
        bat_to_grid_var = m_resiliencesimulator[Symbol("dvBatToGrid_"*n)]
        @constraint(m_resiliencesimulator, [ts=1:TimeSteps],  binary_var[ts] => {grid_to_bat_var[ts] == 0.0})
        @constraint(m_resiliencesimulator, [ts=1:TimeSteps],  binary_var[ts] => {pv_to_bat_var[ts]   == 0.0})
        @constraint(m_resiliencesimulator, [ts=1:TimeSteps], !binary_var[ts] => {bat_to_load_var[ts] == 0.0})
        @constraint(m_resiliencesimulator, [ts=1:TimeSteps], !binary_var[ts] => {bat_to_grid_var[ts] == 0.0})
    end
    #print("\n resilienceLength_TimeSteps_Input are: $(resilienceLength_TimeSteps_Input)")
    #print("\n Timesteps are: $(TimeSteps)")
    # Constraints for meeting the electric load at each node
    if !(Multinode_Inputs.allow_dropped_load)
        #print("\n Adding constraints for not allowing dropped load")
        @constraint(m_resiliencesimulator, [ts in [1:resilienceLength_TimeSteps_Input]], m_resiliencesimulator[Symbol("dvPVToLoad_"*n)][ts] + 
                                    m_resiliencesimulator[Symbol("dvGridToLoad_"*n)][ts] +
                                    m_resiliencesimulator[Symbol("dvBatToLoadWithEfficiency_"*n)][ts] + 
                                    m_resiliencesimulator[Symbol("dvGenToLoad_"*n)][ts] .== (DataDictionaryForEachNode[n]["loads_kw"][i:(i+resilienceLength_TimeSteps_Input-1)])[ts])

    elseif Multinode_Inputs.allow_dropped_load
        @info("Allowing dropped load in the resilience simulator")
        @constraint(m_resiliencesimulator, [ts in [1:resilienceLength_TimeSteps_Input]], m_resiliencesimulator[Symbol("dvLoadMetMultiplier_"*n)][ts] .>= 0.0) 
        @constraint(m_resiliencesimulator, [ts in [1:resilienceLength_TimeSteps_Input]], m_resiliencesimulator[Symbol("dvLoadMetMultiplier_"*n)][ts] .<= 1.0) 
        @constraint(m_resiliencesimulator, [ts in [1:resilienceLength_TimeSteps_Input]], m_resiliencesimulator[Symbol("dvPVToLoad_"*n)][ts] + 
                                    m_resiliencesimulator[Symbol("dvGridToLoad_"*n)][ts] +
                                    m_resiliencesimulator[Symbol("dvBatToLoadWithEfficiency_"*n)][ts] + 
                                    m_resiliencesimulator[Symbol("dvGenToLoad_"*n)][ts] .== (DataDictionaryForEachNode[n]["loads_kw"][i:(i+resilienceLength_TimeSteps_Input-1)][ts]) .* m_resiliencesimulator[Symbol("dvLoadMetMultiplier_"*n)][ts] )

    end                                                
end


function CreateUnbalancedPhasePowerForResilienceSimulator(m, Multinode_Inputs, REopt_inputs_combined, REopt_nodes, TimeSteps)
    # Note: this function was generated with the assistance of AI.
    # The resilience simulator version of CreateUnbalancedPhasePowerForNodes (see multinode.jl for the description of the approach)

    node_phase_power = Dict{String, Any}()

    for p in REopt_inputs_combined
        node = p.s.site.node
        if !(string(node) in string.(REopt_nodes)) || (PhaseBalancingApproachForNode(Multinode_Inputs, p) != "unbalanced")
            continue
        end

        n = string(node)
        node_phases = collect(p.s.settings.phase_numbers)
        number_of_node_phases = length(node_phases)

        pv_on_phase = "dvPVOnPhase_"*n
        gen_on_phase = "dvGenOnPhase_"*n
        discharge_on_phase = "dvBatDischargeOnPhase_"*n
        charge_on_phase = "dvBatChargeOnPhase_"*n
        for name in [pv_on_phase, gen_on_phase, discharge_on_phase, charge_on_phase]
            m[Symbol(name)] = @variable(m, [ph in node_phases, ts in 1:TimeSteps], base_name=name, lower_bound=0)
        end

        @constraint(m, [ts in 1:TimeSteps], sum(m[Symbol(pv_on_phase)][ph, ts] for ph in node_phases) == 
                        m[Symbol("dvPVToGrid_"*n)][ts] + m[Symbol("dvPVToBat_"*n)][ts] + m[Symbol("dvPVToLoad_"*n)][ts])
        @constraint(m, [ts in 1:TimeSteps], sum(m[Symbol(gen_on_phase)][ph, ts] for ph in node_phases) == 
                        m[Symbol("dvGenToGrid_"*n)][ts] + m[Symbol("dvGenToLoad_"*n)][ts])
        @constraint(m, [ts in 1:TimeSteps], sum(m[Symbol(discharge_on_phase)][ph, ts] for ph in node_phases) == 
                        m[Symbol("dvBatToGridWithEfficiency_"*n)][ts] + m[Symbol("dvBatToLoadWithEfficiency_"*n)][ts])
        @constraint(m, [ts in 1:TimeSteps], sum(m[Symbol(charge_on_phase)][ph, ts] for ph in node_phases) == 
                        m[Symbol("dvPVToBat_"*n)][ts] + m[Symbol("dvGridToBat_"*n)][ts])

        technology_and_battery_power = @expression(m, [ph in node_phases, ts in 1:TimeSteps],
            m[Symbol(pv_on_phase)][ph, ts] + m[Symbol(gen_on_phase)][ph, ts] + m[Symbol(discharge_on_phase)][ph, ts] - m[Symbol(charge_on_phase)][ph, ts]
        )

        node_phase_power[n] = @expression(m, [ph in node_phases, ts in 1:TimeSteps],
            (m[Symbol("TotalExport_"*n)][ts] - m[Symbol("dvGridPurchase_"*n)][ts]) / number_of_node_phases +
            technology_and_battery_power[ph, ts] - sum(technology_and_battery_power[ph2, ts] for ph2 in node_phases) / number_of_node_phases
        )
    end

    return node_phase_power
end


function Connect_To_PMD_Model(resilience_scenario, pm, Multinode_Inputs, data_math_mn, resilienceLength_TimeSteps_Input, LineInfo_PMD, REopt_inputs_combined;
                              cached_pmd_info=nothing)
    # Link the power export decision variables to the PMD model
    resilience_timesteps = collect(1:resilienceLength_TimeSteps_Input)

    REopt_nodes = REopt.GenerateREoptNodesList(Multinode_Inputs)

    # Reuse cached generate_PMD_information results if available
    if cached_pmd_info === nothing
        gen_name2ind, load_phase_dictionary, gen_ind_e_to_REopt_node = generate_PMD_information(Multinode_Inputs, REopt_nodes, REopt_inputs_combined, data_math_mn)
    else
        gen_name2ind, load_phase_dictionary, gen_ind_e_to_REopt_node = cached_pmd_info
    end

    # Allocate the power of the nodes that use the "unbalanced" phase_balancing_approach_for_multiphase_node_export to the phases of the node
    node_phase_power = CreateUnbalancedPhasePowerForResilienceSimulator(pm.model, Multinode_Inputs, REopt_inputs_combined, REopt_nodes, resilienceLength_TimeSteps_Input)
    p_for_node = Dict(string(p.s.site.node) => p for p in REopt_inputs_combined)
    phase_of_generator = Dict{Int, Int}() # The phase that each PMD generator is for (used for the multiphase nodes)

    #gen_name2ind = Dict(gen["name"] => gen["index"] for (_,gen) in data_math_mn["nw"]["1"]["gen"])
    
    if Multinode_Inputs.number_of_phases == 1
        REopt_gen_ind_e = [gen_name2ind["REopt_gen_$e"] for e in REopt_nodes]
    
    elseif Multinode_Inputs.number_of_phases in [2,3]

        REopt_gen_ind_e = []
        if Multinode_Inputs.display_information_during_modeling_run 
            print("\n Gen name to index, resilience simulator: ")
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
                           
    for e in REopt_gen_ind_e  #Note: the REopt_gen_ind_e does not contain the facility meter
        
        node = gen_ind_e_to_REopt_node[e]
        number_of_phases_at_load = length(load_phase_dictionary[node])

        if PhaseBalancingApproachForNode(Multinode_Inputs, p_for_node[string(node)]) == "balanced"
            JuMP.@constraint(pm.model, [k in resilience_timesteps],  
                                PowerModelsDistribution.var(pm, k, :pg, e).data[1] == (1/number_of_phases_at_load) * (pm.model[Symbol("TotalExport_"*string(node))][k] - pm.model[Symbol("dvGridPurchase_"*string(node))][k])   # negative power "generation" is a load
            )
        else
            # "unbalanced": the power of the PMD generator for this phase is the net power that the node's technologies and batteries allocate to the phase (each PMD generator has one conductor, so .data[1] is for the generator's own phase)
            JuMP.@constraint(pm.model, [k in resilience_timesteps],  
                                PowerModelsDistribution.var(pm, k, :pg, e).data[1] == node_phase_power[string(node)][phase_of_generator[e], k]
            )
        end
        # TODO: add reactive power to the REopt nodes
        if Multinode_Inputs.model_subtype != "NFAUPowerModel"
            JuMP.@constraint(pm.model, [k in resilience_timesteps],
                                PowerModelsDistribution.var(pm, k, :qg, e).data[1]  == 0.0 #(1/number_of_phases_at_load) * (m[Symbol("TotalExport_"*string(gen_ind_e_to_REopt_node[e]))][k] - m[Symbol("dvGridPurchase_"*string(gen_ind_e_to_REopt_node[e]))][k]) 
            )
        end
    end
    
    if "substation_outage" in keys(resilience_scenario)
        if resilience_scenario["substation_outage"] == true
            # Prevent power from entering the multinode to simulate a power outage.
            substation_line_index = LineInfo_PMD[lowercase(Multinode_Inputs.substation_line)]["index"]
            timestep_for_network_data = 1 # collect the network configuration information from timestep 1, which assumes that the network is not changing (fair to assume with the REopt integration)
            branch_sub = PowerModelsDistribution.ref(pm, timestep_for_network_data, :branch, substation_line_index)
            f_bus = branch_sub["f_bus"]
            t_bus = branch_sub["t_bus"]
            f_connections = branch_sub["f_connections"]
            t_connections = branch_sub["t_connections"]
            f_idx = (substation_line_index, f_bus, t_bus)
            t_idx = (substation_line_index, t_bus, f_bus)

            for PMD_time_step in resilience_timesteps
                p_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :p, f_idx)[c] for c in f_connections]
                p_to = [PowerModelsDistribution.var(pm, PMD_time_step, :p, t_idx)[c] for c in t_connections]

                if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                    q_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :q, f_idx)[c] for c in f_connections]
                    q_to = [PowerModelsDistribution.var(pm, PMD_time_step, :q, t_idx)[c] for c in t_connections]
                end

                # p_fr, p_to, q_fr, and q_to are vectors ordered like f_connections and t_connections, so they are indexed by position (the connection numbers are not necessarily 1, 2, 3)
                JuMP.@constraint(pm.model, [k in eachindex(p_fr)], p_fr[k] == 0)  # The _fr and _to variables are just indicating power flow in either direction on the line. In PMD, there is a constraint that requires  p_to = -p_fr 
                JuMP.@constraint(pm.model, [k in eachindex(p_to)], p_to[k] == 0)  # TODO test removing the "fr" constraints here in order to reduce the # of constraints in the model
                if Multinode_Inputs.model_subtype != "NFAUPowerModel"
                    if Multinode_Inputs.number_of_phases == 1        
                        JuMP.@constraint(pm.model, [k in eachindex(q_fr)], q_fr[k] == 0)
                        JuMP.@constraint(pm.model, [k in eachindex(q_to)], q_to[k] == 0)
                    else
                        JuMP.@constraint(pm.model, [k in eachindex(q_fr)], -Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar <= q_fr[k] <= Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar)
                        JuMP.@constraint(pm.model, [k in eachindex(q_to)], -Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar <= q_to[k] <= Multinode_Inputs.external_reactive_power_support_per_phase_maximum_kvar)    
                    end
                end
            end
        end
    end


end


function AddConstraintsFromLineUpgrades(pm, resilienceLength_TimeSteps_Input, LineInfo, line_upgrade_options_each_line, line_upgrade_results)
    
    resilience_timesteps = collect(1:resilienceLength_TimeSteps_Input)

    max_amps_by_line = Dict(line_upgrade_results.Line[r] => line_upgrade_results[r, :MaximumRatedAmps]
                            for r in 1:nrow(line_upgrade_results))

    for line in keys(line_upgrade_options_each_line)

        max_amps_line = max_amps_by_line[line]
        voltage_kv    = LineInfo[line]["line_to_neutral_voltage_kv"] # From the PMD model, as is done in the main model
        power_limit   = max_amps_line * voltage_kv # The limit for each phase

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

        for PMD_time_step in resilience_timesteps            
            p_fr = [PowerModelsDistribution.var(pm, PMD_time_step, :p, f_idx)[c] for c in f_connections]
            p_to = [PowerModelsDistribution.var(pm, PMD_time_step, :p, t_idx)[c] for c in t_connections]
            
            for k in eachindex(p_fr)
                @constraint(pm.model, p_fr[k] <=  power_limit)
                @constraint(pm.model, p_fr[k] >= -power_limit)
            end

            for k in eachindex(p_to)
                @constraint(pm.model, p_to[k] <=  power_limit) 
                @constraint(pm.model, p_to[k] >= -power_limit) 
            end
        end
    end
end


function AddSwitchPositionsToResilienceSimulator(pm, Multinode_Inputs, resilience_scenario, REopt_inputs_combined, LineInfo_PMD, data_eng, resilienceLength_TimeSteps_Input)
    # Note: this function was generated with the assistance of AI.
    # Applies the switch positions to every time step of a resilience simulator run. Each switch is in its default position (default_position_of_switches), 
    # unless the resilience scenario sets a non-default position for it (non_default_switch_modes). 
    non_default_switch_modes = get(resilience_scenario, "non_default_switch_modes", Dict())
    for switch in keys(non_default_switch_modes)
        if !haskey(Multinode_Inputs.default_position_of_switches, switch)
            throw(@error("Switch $(switch) in the non_default_switch_modes of the resilience scenario is not defined in the default_position_of_switches input."))
        end
    end

    for (switch, default_position) in Multinode_Inputs.default_position_of_switches
        switch_position = get(non_default_switch_modes, switch, default_position)
        if switch_position == "open"
            RestrictLinePowerFlow(Multinode_Inputs, REopt_inputs_combined, pm, pm.model, switch, collect(1:resilienceLength_TimeSteps_Input), LineInfo_PMD, data_eng; 
                                  Switches_Open=true, ResilienceSimulator=true, ResilienceEventLength_Timesteps=resilienceLength_TimeSteps_Input)
        elseif switch_position != "closed"
            throw(@error("The position of switch $(switch) must be \"open\" or \"closed\", not \"$(switch_position)\"."))
        end
    end
end


function AddConstraintsForDeenergizedLines(pm, Multinode_Inputs, resilience_scenario, REopt_inputs_combined, LineInfo_PMD, data_eng, resilienceLength_TimeSteps_Input)
    # Note: this function was generated with the assistance of AI.
    for line in DeenergizedLinesFromResilienceScenario(resilience_scenario)
        RestrictLinePowerFlow(Multinode_Inputs, REopt_inputs_combined, pm, pm.model, line, collect(1:resilienceLength_TimeSteps_Input), LineInfo_PMD, data_eng; 
                              Switches_Open=true, ResilienceSimulator=true, ResilienceEventLength_Timesteps=resilienceLength_TimeSteps_Input)
    end
end


function AddConstraintsForDeenergizedTransformers(pm, Multinode_Inputs, resilience_scenario, data_eng, resilienceLength_TimeSteps_Input)
    # Note: this function was generated with the assistance of AI.
    AddZeroPowerForDeenergizedTransformers(Multinode_Inputs, pm, data_eng, DeenergizedTransformersFromResilienceScenario(resilience_scenario), collect(1:resilienceLength_TimeSteps_Input); 
                                           ResilienceSimulator=true, ResilienceEventLength_Timesteps=resilienceLength_TimeSteps_Input)
end


function AddConstraintsForDeenergizedGenerationAndStorage(m, resilience_scenario, NodeList, resilienceLength_TimeSteps_Input)
    # Note: this function was generated with the assistance of AI.

    deenergized_assets = DeenergizedGenerationAndStorageFromResilienceScenario(resilience_scenario)
    
    for n in NodeList
        for asset in get(deenergized_assets, lowercase(n), String[])
            for ts in 1:resilienceLength_TimeSteps_Input
                if asset == "PV"
                    @constraint(m, m[Symbol("dvPVToLoad_"*n)][ts] == 0)
                    @constraint(m, m[Symbol("dvPVToBat_"*n)][ts] == 0)
                    @constraint(m, m[Symbol("dvPVToGrid_"*n)][ts] == 0)
                elseif asset == "Generator"
                    @constraint(m, m[Symbol("dvGenToLoad_"*n)][ts] == 0)
                    @constraint(m, m[Symbol("dvGenToGrid_"*n)][ts] == 0)
                elseif asset == "ElectricStorage"
                    @constraint(m, m[Symbol("dvBatToLoad_"*n)][ts] == 0)
                    @constraint(m, m[Symbol("dvBatToGrid_"*n)][ts] == 0)
                    @constraint(m, m[Symbol("dvPVToBat_"*n)][ts] == 0)
                    @constraint(m, m[Symbol("dvGridToBat_"*n)][ts] == 0)
                end
            end
        end
    end
end


function AddSubstationLimitsToResilienceSimulator(pm, Multinode_Inputs, resilience_scenario, REopt_inputs_combined, LineInfo_PMD, data_eng, resilienceLength_TimeSteps_Input)
    # Note: this function was generated with the assistance of AI.
    # If the resilience scenario does not have a substation outage, the substation is connected, so the substation import and export limits apply to the power flow through the 
    # substation line during every time step of the resilience simulator run (as they do in the main model). If the scenario has a substation outage, the power flow through the 
    # substation line is already set to zero (see Connect_To_PMD_Model).
    if get(resilience_scenario, "substation_outage", false) == true
        return
    end

    # The export limit is zero if the model does not allow power to be exported beyond the substation. An infinite import limit means that there is no import limit
    export_limit = Multinode_Inputs.allow_export_beyond_substation ? Multinode_Inputs.substation_export_limit : 0
    import_limit = isfinite(Multinode_Inputs.substation_import_limit) ? Multinode_Inputs.substation_import_limit : 1E10 # 1E10 is the default for RestrictLinePowerFlow, which is a limit that does not restrict the flow

    RestrictLinePowerFlow(Multinode_Inputs, REopt_inputs_combined, pm, pm.model, Multinode_Inputs.substation_line, collect(1:resilienceLength_TimeSteps_Input), LineInfo_PMD, data_eng; 
                          Substation_Export_Limit=export_limit, Substation_Import_Limit=import_limit, ResilienceSimulator=true, ResilienceEventLength_Timesteps=resilienceLength_TimeSteps_Input)
end


function TransformerRatingOverridesFromUpgradeResults(transformer_upgrade_results)
    # Note: This function was generated with the assistance of AI.
    # The rating (kW for each phase, which is the rating in kVA divided by the number of phases, as in the main model) of each transformer that is in the transformer upgrade results 
    # (the results from the main optimization), with the lowercase names of the transformers as the keys. 
    overrides = Dict{String, Any}()
    if transformer_upgrade_results isa DataFrame
        for r in 1:nrow(transformer_upgrade_results)
            overrides[lowercase(string(transformer_upgrade_results.Transformer[r]))] = transformer_upgrade_results.MaximumRatedPowerKva[r] / transformer_upgrade_results.NumberOfPhases[r]
        end
    end
    return overrides
end


function RetrieveBatteryEfficienciesForEachNode(REoptInputs_Combined, node)
    # This function was written with the support of AI
    for p in REoptInputs_Combined
        if string(p.s.site.node) == string(node) && haskey(p.s.storage.attr, "ElectricStorage")
            attr = p.s.storage.attr["ElectricStorage"]
            return attr.charge_efficiency, attr.discharge_efficiency
        end
    end
    return 1.0, 1.0  # No battery at this node
end


function RetrieveBatteryInitialChargeForEachNode(REoptInputs_Combined, node, battery_charge_series_kwh, battery_size_kwh)
    # Note: this function was generated with the assistance of AI.
    # Returns the battery charge (kWh) at the start of the first time step of the main model
    for p in REoptInputs_Combined
        if string(p.s.site.node) == string(node) && haskey(p.s.storage.attr, "ElectricStorage")
            attr = p.s.storage.attr["ElectricStorage"]
            if hasproperty(attr, :optimize_soc_init_fraction) && attr.optimize_soc_init_fraction
                return battery_charge_series_kwh[end] # The main model constrains the initial charge to equal the final charge
            else
                return attr.soc_init_fraction * battery_size_kwh
            end
        end
    end
    return 0.0  # No battery at this node
end


function GenerateInputsForResilienceSimulator(Multinode_Inputs, REopt_results, REoptInputs_Combined)
    results = REopt_results
                        
    TimeSteps = collect(1:(8760*Multinode_Inputs.time_steps_per_hour))
    NodeList = string.(GenerateREoptNodesList(Multinode_Inputs))
    
    # Define the critical loads
    critical_loads_kw = Dict([])
    if Multinode_Inputs.critical_load_method == "Fraction"
        for i in 1:length(NodeList)
            if results[NodeList[i]]["ElectricLoad"]["annual_calculated_kwh"] > 1
                critical_loads_kw[NodeList[i]] = Multinode_Inputs.critical_load_fraction[NodeList[i]] * Multinode_Inputs.load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method[NodeList[i]]
            else
                critical_loads_kw[NodeList[i]] = zeros(8760*Multinode_Inputs.time_steps_per_hour)
            end
        end
    elseif Multinode_Inputs.critical_load_method == "TimeSeries"
        for i in 1:length(NodeList)
            if results[NodeList[i]]["ElectricLoad"]["annual_calculated_kwh"] > 1
                critical_loads_kw[NodeList[i]] = Multinode_Inputs.critical_load_timeseries[NodeList[i]]
            else
                critical_loads_kw[NodeList[i]] = zeros(8760*Multinode_Inputs.time_steps_per_hour)
            end
        end
    else
        throw(@error("Invalid method for generating a critical load was provided"))
    end

    # Initiate the dictionary with data from the first node
    if "ElectricStorage" in keys(results[NodeList[1]])
        if length(results[NodeList[1]]["ElectricStorage"]["soc_series_fraction"]) > 0
            BatteryChargekwh = results[NodeList[1]]["ElectricStorage"]["soc_series_fraction"]*results[NodeList[1]]["ElectricStorage"]["size_kwh"]
            Batterykw = results[NodeList[1]]["ElectricStorage"]["size_kw"]
            Batterykwh = results[NodeList[1]]["ElectricStorage"]["size_kwh"]
        else
            BatteryChargekwh = 0*ones(length(TimeSteps))
            Batterykw = 0
            Batterykwh = 0
        end 
    else
        BatteryChargekwh = 0*ones(length(TimeSteps))
        Batterykw = 0
        Batterykwh = 0
    end 

    if "PV" in keys(results[NodeList[1]])
        if results[NodeList[1]]["PV"]["size_kw"] > 0
            PVProductionProfile_results = round.(((results[NodeList[1]]["PV"]["production_factor_series"])*results[NodeList[1]]["PV"]["size_kw"]), digits = 3)
        else
            PVProductionProfile_results = zeros(length(TimeSteps))
        end
    else
        PVProductionProfile_results = zeros(length(TimeSteps))
    end

    if "Generator" in keys(results[NodeList[1]])
        GeneratorSize_results = results[NodeList[1]]["Generator"]["size_kw"]
        if NodeList[1] in keys(Multinode_Inputs.generator_fuel_gallon_available)
            generator_fuel_gallon_available = Multinode_Inputs.generator_fuel_gallon_available[NodeList[1]]
        else
            generator_fuel_gallon_available = 0
        end
    else
        GeneratorSize_results = 0
        generator_fuel_gallon_available = 0
    end

    # Enter data into the dictionary
    charge_efficiency, discharge_efficiency = RetrieveBatteryEfficienciesForEachNode(REoptInputs_Combined, NodeList[1])
    initial_battery_charge_kwh = RetrieveBatteryInitialChargeForEachNode(REoptInputs_Combined, NodeList[1], BatteryChargekwh, Batterykwh)
    DataDictionaryForEachNode = Dict([
        (NodeList[1],Dict([
            ("loads_kw", critical_loads_kw[NodeList[1]]), 
            ("PVproductionprofile",  PVProductionProfile_results ),
            ("GeneratorSize", GeneratorSize_results),
            ("Battery_charge_kwh",  BatteryChargekwh),
            ("Battery_initial_charge_kwh", initial_battery_charge_kwh),
            ("Battery_kw", Batterykw),
            ("Battery_kwh", Batterykwh),
            ("Fuel_tank_capacity_gal", generator_fuel_gallon_available),
            ("battery_charge_efficiency",charge_efficiency),
            ("battery_discharge_efficiency", discharge_efficiency)
            ])),
        ])

    # Add additional dictionaries to the main dictionary for the additional nodes, depending on how many nodes there are
    for i in 2:length(NodeList)
        if "ElectricStorage" in keys(results[NodeList[i]])
            if length(results[NodeList[i]]["ElectricStorage"]["soc_series_fraction"]) > 0
                BatteryChargekwh_B = results[NodeList[i]]["ElectricStorage"]["soc_series_fraction"]*results[NodeList[i]]["ElectricStorage"]["size_kwh"]
                Batterykw_B = results[NodeList[i]]["ElectricStorage"]["size_kw"]
                Batterykwh_B = results[NodeList[i]]["ElectricStorage"]["size_kwh"]
            else
                BatteryChargekwh_B = 0*ones(length(TimeSteps))
                Batterykw_B = 0
                Batterykwh_B = 0  
            end      
        else 
            BatteryChargekwh_B = 0*ones(length(TimeSteps))
            Batterykw_B = 0
            Batterykwh_B = 0
        end

        charge_efficiency, discharge_efficiency = RetrieveBatteryEfficienciesForEachNode(REoptInputs_Combined, NodeList[i]) 
        initial_battery_charge_kwh_B = RetrieveBatteryInitialChargeForEachNode(REoptInputs_Combined, NodeList[i], BatteryChargekwh_B, Batterykwh_B)

        if "PV" in keys(results[NodeList[i]])
            if results[NodeList[i]]["PV"]["size_kw"] > 0
                PVProductionProfile_results_B = round.(((results[NodeList[i]]["PV"]["production_factor_series"])*results[NodeList[i]]["PV"]["size_kw"]), digits = 3)
            else
                PVProductionProfile_results_B = zeros(length(TimeSteps))
            end
        else
            PVProductionProfile_results_B = zeros(length(TimeSteps))
        end
        
        if "Generator" in keys(results[NodeList[i]])
            GeneratorSize_results_B = results[NodeList[i]]["Generator"]["size_kw"]
            if NodeList[i] in keys(Multinode_Inputs.generator_fuel_gallon_available)
                generator_fuel_gallon_available = Multinode_Inputs.generator_fuel_gallon_available[NodeList[i]]
            else
                generator_fuel_gallon_available = 0
            end 
        else
            GeneratorSize_results_B = 0
            generator_fuel_gallon_available = 0
        end 
        DictionaryToAdd = Dict([
            (NodeList[i],Dict([
                ("loads_kw", critical_loads_kw[NodeList[i]]),
                ("PVproductionprofile", PVProductionProfile_results_B),
                ("GeneratorSize", GeneratorSize_results_B),
                ("Battery_charge_kwh", BatteryChargekwh_B),
                ("Battery_initial_charge_kwh", initial_battery_charge_kwh_B),
                ("Battery_kw", Batterykw_B),
                ("Battery_kwh", Batterykwh_B),
                ("Fuel_tank_capacity_gal", generator_fuel_gallon_available),
                ("battery_charge_efficiency",charge_efficiency),
                ("battery_discharge_efficiency", discharge_efficiency)
                ])),
        ]) 
        merge!(DataDictionaryForEachNode, DictionaryToAdd)
    end 
return DataDictionaryForEachNode
end


function PrepareInputsForresilienceSimulator(Multinode_Inputs, resilienceLength_TimeSteps_Input, NumberOfresiliencesToTest)
    randomly_ordered_timesteps = RandomlyOrderedTimesteps() 
    if Multinode_Inputs.time_steps_per_hour == 1
        resilience_start_timesteps = randomly_ordered_timesteps["8760"]
    elseif Multinode_Inputs.time_steps_per_hour == 2
        resilience_start_timesteps = randomly_ordered_timesteps["17540"]
    elseif Multinode_Inputs.time_steps_per_hour == 4
        resilience_start_timesteps = randomly_ordered_timesteps["35040"]
    else
        throw(@error("The defined time steps per hour are currently not compatible with the resilience simulator"))
    end
    
    NumberOfTimeSteps = Multinode_Inputs.time_steps_per_hour * 8760
    RunNumber_limit = NumberOfTimeSteps - (resilienceLength_TimeSteps_Input+1) 
    resilience_start_timesteps_filtered = resilience_start_timesteps[resilience_start_timesteps .< RunNumber_limit]
    RunNumber_limit = length(resilience_start_timesteps_filtered) # The number of start time steps that are available to test

    if RunNumber_limit < NumberOfresiliencesToTest
        @warn "The number of possible resiliences to test is less than the number of resiliences requested by the user. $(RunNumber_limit) will be evaluated instead of $(NumberOfresiliencesToTest)."
        RunNumber = RunNumber_limit
    else
        RunNumber = NumberOfresiliencesToTest
    end

    resilience_start_timesteps_checked = resilience_start_timesteps_filtered[1:RunNumber]
 
    if Multinode_Inputs.model_type == "PowerModelsDistribution" 
        resilienceSimulator_LineFromSubstationToFacilityMeter = lowercase(Multinode_Inputs.substation_line) #substation_node*"-"*Multinode_Inputs.facilitymeter_node
    end

    return resilienceSimulator_LineFromSubstationToFacilityMeter, RunNumber, resilience_start_timesteps_checked
end
  

function InterpretResult(TimeStepsNotSolved, TerminationStatus, SuccessfullySolved, Multinode_Inputs, x, i, m_resiliencesimulator, DataDictionaryForEachNode, resilienceLength_TimeSteps_Input, TimeStamp, TotalTimeSteps, NodeList)
    if TerminationStatus == "OPTIMAL"
        SuccessfullySolved = SuccessfullySolved + 1
        resilience_survival_result = 1 # a value of 1 indicates that the resilience was survived
        
        # TODO: calculate the amount of generator fuel that remains, for example: RemainingFuel = value.(m_resiliencesimulator[Symbol("FuelLeft_3")]) + value.(m_resiliencesimulator[Symbol("FuelLeft_10")])
                
    else
        push!(TimeStepsNotSolved, i)
        resilience_survival_result = 0 # a value of 0 indicates that the resilience was not survived
    end 

    return resilience_survival_result, SuccessfullySolved, TimeStepsNotSolved
end


function PrepareOptimizer(pm, Multinode_Inputs)
    set_optimizer(pm.model, Multinode_Inputs.optimizer) 
    
    if string(Multinode_Inputs.optimizer) == "Xpress.Optimizer"
        set_optimizer_attribute(pm.model, "MIPRELSTOP", Multinode_Inputs.optimizer_tolerance)
        set_optimizer_attribute(pm.model, "OUTPUTLOG", Multinode_Inputs.log_solver_output_to_console ? 1 : 0)
    elseif string(Multinode_Inputs.optimizer) == "Gurobi.Optimizer"
        set_optimizer_attribute(pm.model, "MIPGap", Multinode_Inputs.optimizer_tolerance)
        set_optimizer_attribute(pm.model, "OutputFlag", Multinode_Inputs.log_solver_output_to_console ? 1 : 0)  
        set_optimizer_attribute(pm.model, "LogToConsole", Multinode_Inputs.log_solver_output_to_console ? 1 : 0)
    elseif string(Multinode_Inputs.optimizer) == "HiGHS.Optimizer"
        set_optimizer_attribute(pm.model, "mip_rel_gap", Multinode_Inputs.optimizer_tolerance)
        set_optimizer_attribute(pm.model, "output_flag", false)
        set_optimizer_attribute(pm.model, "log_to_console", false)
    else
        @info "The solver's default tolerance and log settings are being used for the optimization"
    end

end


function DisplayResultsSummary(SuccessfullySolved, RunNumber, resilienceLength_TimeSteps_Input)
    print("\n --- Summary of results ---")
    PercentOfresiliencesSurvived = 100*(SuccessfullySolved/RunNumber)
    print("\n The length of resilience tested is: "*string(resilienceLength_TimeSteps_Input)*" time steps")
    print("\n The number of resiliences survived is: "*string(SuccessfullySolved)*"  of  "*string(RunNumber)*" runs")
    print("\n Percent of resiliences survived: "*string(round(PercentOfresiliencesSurvived, digits = 2))*" % \n")
    return PercentOfresiliencesSurvived
end


function DetermineNodesWithPV(DataDictionaryForEachNode, NodeList)
    # This function determines which nodes have PV
    NodesWithPV = []
    for p in NodeList 
        if maximum(DataDictionaryForEachNode[p]["PVproductionprofile"]) > 0
            push!(NodesWithPV, p)
        end
    end 
    return NodesWithPV
end


function RandomlyOrderedTimesteps() 
    path = joinpath(dirname(pathof(REopt)))
    path = replace(path, "\\" => "/")
    randomly_ordered_timesteps = JSON.parsefile(path*"/multinode/random_vectors_data.json")
    return randomly_ordered_timesteps
end


function CreateRandomVectorOrder(filepath, vector1, vector2, vector3)
    # This function saves a random ordering of vector data for the resilience simulator
        #=
        # Use this code to create inputs into the function:
        vector_8760_ordered = collect(1:8760)
        vector_8760_randomly_unordered = Random.shuffle(vector_8760_ordered)
        
        vector_17540_ordered = collect(1:17540)
        vector_17540_randomly_unordered = Random.shuffle(vector_17540_ordered)
        
        vector_35040_ordered = collect(1:35040)
        vector_35040_randomly_unordered = Random.shuffle(vector_35040_ordered)

        CreateRandomVectorOrder(filepath, vector_8760_randomly_unordered, vector_17540_randomly_unordered, vector_35040_randomly_unordered
        =#

    vector_8760_randomly_unordered = vector1
    vector_17540_randomly_unordered = vector2
    vector_35040_randomly_unordered = vector3

    data = Dict(["8760" => vector_8760_randomly_unordered,
                 "17540" => vector_17540_randomly_unordered,
                 "35040" => vector_35040_randomly_unordered
                ])
    
    open(filepath*"/random_vectors_data.json", "w") do x
        JSON.print(x, data)
    end

    # Visualize some distributions of the data
    lengths = [100,250,500,1000]
    
    for length in lengths

        selected_values = vector_8760_randomly_unordered[1:length]
        time_of_day = zeros(length)
        day_of_year = zeros(length)
        for x in collect(1:length)
            time_of_day[x] = selected_values[x] % 24
            day_of_year[x] = ceil(selected_values[x] / 24)
        end
        Plots.histogram(time_of_day, bins=range(0,24, length=25))
        Plots.xlabel!("Hour of Day")
        Plots.ylabel!("Occurances")
        display(Plots.title!("Time of day distribution, $(length) tests"))
        Plots.histogram(day_of_year, bins=0:7:371)
        Plots.xlabel!("Day of Year")
        Plots.ylabel!("Occurances")
        display(Plots.title!("Day of year distribution, $(length) tests"))
    end
end


