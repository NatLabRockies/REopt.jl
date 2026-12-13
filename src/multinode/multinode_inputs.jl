# REopt®, Copyright (c) Alliance for Sustainable Energy, LLC. See also https://github.com/NREL/REopt.jl/blob/master/LICENSE.
 
"""
`multinode` is an optional input with the following keys and default values:

    bus_coordinates::String="",  # Location of the csv document with the bus coordinates
    PMD_network_input::Any,
    multinode_type::String="BehindTheMeter",  # Options: "BehindTheMeter", "CommunityDistrict", or "Offgrid"
    model_type::String="PowerModelsDistribution",  #Options: "PowerModelsDistribution",
    model_subtype::String="LPUBFDiagPowerModel", # Options: "LPUBFDiagPowerModel", "ACPUPowerModel"
    run_BAU_case::Bool=true,
    optimizer::Any, # Such as HiGHS.Optimizer
    optimizer_tolerance::Float64=0.001, # Only works for Xpress, HiGHS, and Gurobi
    log_solver_output_to_console::Bool=true, # Log the output from the solver to the console
    PMD_time_steps::Any=collect(1:24), # By default, apply the PMD model to the first 24 timesteps of the model
    apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD::Bool=true,
    REopt_inputs_list::Array=[],
    
    number_of_phases::Real=1,
    bus_phase_voltage_lower_bound_per_unit::Float64=0.95,
    bus_phase_voltage_upper_bound_per_unit::Float64=1.05,
    bus_neutral_voltage_upper_bound_per_unit::Float64=0.1, 
    facilitymeter_node::String="",
    substation_node::String="",
    substation_line::String="",
    allow_export_beyond_substation::Bool=false,
    substation_export_limit::Real=0,
    substation_import_limit::Real=Inf, # The maximum total power imported through the substation line (kW). The default of Inf means that there is no limit
    external_reactive_power_support_per_phase_maximum_kvar::Real=1000000, # Because multi-node does not model reactive power, but reactive power may be needed for the power systems modeling, this value enables reactive power to flow from the substation to all parts of the network, regardless of if there is a grid outage or a switch is open

    model_line_upgrades::Bool=false,
    line_upgrade_options::Dict=Dict(), # Each option is a dictionary with the keys "locations" (the names of the lines that can be upgraded), "max_amps" (the current rating of each conductor), and "cost_per_meter". The line in the dss file is the existing line (at no cost) for each line that is listed in an option, with the current rating (emergamps) that PowerModelsDistribution assigns to the line, so the existing line should not be defined as an option.
    model_transformer_upgrades::Bool=false,
    transformer_upgrade_options::Dict=Dict(), # Each option is a dictionary with the keys "transformers" (the names of the transformers in the dss file that can be upgraded), "max_power_kva" (the rating of the transformer), "number_of_phases" (1, 2, or 3; this must equal the number of phases of every transformer listed), and "cost_per_transformer". The transformer in the dss file is the existing transformer (at no cost) for each transformer that is listed in an option.
    default_position_of_switches::Dict=Dict(), # dictionary indicating the default position of each switch (must be "open" or "closed")

    resilience_scenarios::Dict=Dict(),
    run_resilience_simulator::Bool=false,
    allow_dropped_load::Bool=false,
    resilience_simulator_generator_gallons_per_kwh::Real=0.02457,
    critical_load_method::String="Fraction",
    critical_load_fraction::Dict=Dict(), # Keys are the node numbers (as strings), values are the critical load fractions
    critical_load_timeseries::Dict=Dict(), # Keys are the node numbers (as strings), values are the critical load time series
    number_of_resilience_events_to_simulate::Real=0,
    
    time_steps_per_hour::Real=0,
    generator_fuel_gallon_available::Dict=Dict(),
    generators_only_run_during_grid_outage::Bool=false,
    battery_min_soc_fraction_not_during_resilience_events::Real=0.2,
    battery_min_soc_fraction_during_grid_resilience_events::Real=0.0,
    battery_recharge_hours_after_grid_outage::Real=24, # Number of hours after each grid outage during which battery_min_soc_fraction_not_during_resilience_events is not applied (battery_min_soc_fraction_during_grid_resilience_events is applied instead), giving the battery time to recharge
    generate_dictionary_for_plotting::Bool=false,
    number_of_plots_from_resilience_simulator::Real=0,
  
    generate_same_pv_production_profile_for_each_node::Bool=false,
    pv_inputs_for_standardized_pv_production_profile::Dict=Dict(), 
    
    display_information_during_modeling_run::Bool=false, # This can be helpful for debugging a model
    include_additional_outputs_into_the_combined_results_dictionary::Bool=false,
    
    fault_analysis::Dict=Dict(),
    allow_bus_voltage_violations::Bool=false,
    bus_per_unit_voltage_target_upper_bound::Real=1.05,
    bus_per_unit_voltage_target_lower_bound::Real=0.95,
    cost_per_voltage_violation_per_timestep::Real=1000,
    allow_line_flow_constraint_violations::Bool=false, 
    allowed_line_flow_fraction_increase::Real=0.1, # The fraction that the flow on a line can be above the line's rating when allow_line_flow_constraint_violations is true (for example, 0.25 allows 125% of the rating)
    line_flow_violation_cost::Real=100, 
    allow_transformer_power_violation::Bool=false, # If true, the real power through each phase of a transformer can be above the transformer's rating (the nominal kVA divided by the number of phases), at a cost
    transformer_power_variation_allowance_fraction::Real=0.75, # The fraction that the power through a transformer phase can be above the rating when allow_transformer_power_violation is true (for example, 0.75 allows 175% of the rating)
    cost_per_transformer_power_violation::Real=1000, # The cost (in dollars) for each kW of power above the transformer's rating, for each time step (the largest violation of the phases of a transformer is used). This is a penalty and it is not scaled to a full year
    allow_dropped_load_in_main_optimization::Bool=false,
    cost_per_kwh_dropped_load::Real=100,
    run_Xpress_model_presolve::Bool=true,  
    run_IIS_on_nonoptimal_models::Bool=false,
    load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method::Array=[]

The `grid_available_timesteps`, `grid_outage_timesteps`, and `battery_recharge_timesteps_after_grid_outage` fields of the struct are not inputs. They are derived from
`resilience_scenarios` (the scenarios with a `substation_outage`), and `battery_recharge_hours_after_grid_outage`.
"""

mutable struct MultinodeInputs <: AbstractMultinode
    bus_coordinates
    PMD_network_input
    multinode_type
    model_type
    model_subtype
    run_BAU_case
    optimizer
    optimizer_tolerance
    log_solver_output_to_console
    PMD_time_steps
    apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD
    REopt_inputs_list
    number_of_phases
    bus_phase_voltage_lower_bound_per_unit
    bus_phase_voltage_upper_bound_per_unit
    bus_neutral_voltage_upper_bound_per_unit
    facilitymeter_node
    substation_node
    substation_line
    allow_export_beyond_substation
    substation_export_limit
    substation_import_limit
    external_reactive_power_support_per_phase_maximum_kvar
    model_line_upgrades
    line_upgrade_options 
    model_transformer_upgrades
    transformer_upgrade_options
    default_position_of_switches
    resilience_scenarios
    run_resilience_simulator
    allow_dropped_load
    resilience_simulator_generator_gallons_per_kwh
    critical_load_method
    critical_load_fraction
    critical_load_timeseries
    number_of_resilience_events_to_simulate
    time_steps_per_hour
    generator_fuel_gallon_available
    generators_only_run_during_grid_outage
    battery_min_soc_fraction_not_during_resilience_events
    battery_min_soc_fraction_during_grid_resilience_events
    battery_recharge_hours_after_grid_outage
    generate_dictionary_for_plotting
    number_of_plots_from_resilience_simulator
    generate_same_pv_production_profile_for_each_node
    pv_inputs_for_standardized_pv_production_profile 
    display_information_during_modeling_run
    include_additional_outputs_into_the_combined_results_dictionary
    fault_analysis
    allow_bus_voltage_violations
    bus_per_unit_voltage_target_upper_bound
    bus_per_unit_voltage_target_lower_bound
    cost_per_voltage_violation_per_timestep
    allow_line_flow_constraint_violations
    allowed_line_flow_fraction_increase
    line_flow_violation_cost
    allow_transformer_power_violation
    transformer_power_variation_allowance_fraction
    cost_per_transformer_power_violation
    allow_dropped_load_in_main_optimization
    cost_per_kwh_dropped_load
    run_Xpress_model_presolve  
    run_IIS_on_nonoptimal_models
    load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method
    grid_available_timesteps
    grid_outage_timesteps
    battery_recharge_timesteps_after_grid_outage
    model_switches
    switch_open_timesteps
    switch_closed_timesteps
    
    function MultinodeInputs(;
        bus_coordinates::String="",  
        PMD_network_input::Any,
        multinode_type::String="BehindTheMeter", 
        model_type::String="PowerModelsDistribution",
        model_subtype::String="LPUBFDiagPowerModel",
        run_BAU_case::Bool=true, 
        optimizer::Any, 
        optimizer_tolerance::Float64=0.001,
        log_solver_output_to_console::Bool=true,
        PMD_time_steps::Any=collect(1:24),
        apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD::Bool=true,
        REopt_inputs_list::Array=[],
        number_of_phases::Real=1,
        bus_phase_voltage_lower_bound_per_unit::Float64=0.95,
        bus_phase_voltage_upper_bound_per_unit::Float64=1.05,
        bus_neutral_voltage_upper_bound_per_unit::Float64=0.1,
        facilitymeter_node::String="",
        substation_node::String="",
        substation_line::String="",
        allow_export_beyond_substation::Bool=false,
        substation_export_limit::Real=0,
        substation_import_limit::Real=Inf,
        external_reactive_power_support_per_phase_maximum_kvar::Real=1000000,
        model_line_upgrades::Bool=false,
        line_upgrade_options::Dict=Dict(), 
        model_transformer_upgrades::Bool=false,
        transformer_upgrade_options::Dict=Dict(),
        default_position_of_switches::Dict=Dict(),
        resilience_scenarios::Dict=Dict(),
        run_resilience_simulator::Bool=false,
        allow_dropped_load::Bool=false,
        resilience_simulator_generator_gallons_per_kwh::Real=0.02457,
        critical_load_method::String="Fraction",
        critical_load_fraction::Dict=Dict(),
        critical_load_timeseries::Dict=Dict(),
        number_of_resilience_events_to_simulate::Real=0,
        time_steps_per_hour::Real=0,
        generator_fuel_gallon_available::Dict=Dict(),
        generators_only_run_during_grid_outage::Bool=false,
        battery_min_soc_fraction_not_during_resilience_events::Real=0.2,
        battery_min_soc_fraction_during_grid_resilience_events::Real=0.0,
        battery_recharge_hours_after_grid_outage::Real=24,
        generate_dictionary_for_plotting::Bool=false,
        number_of_plots_from_resilience_simulator::Real=0,
        generate_same_pv_production_profile_for_each_node::Bool=false,
        pv_inputs_for_standardized_pv_production_profile::Dict=Dict(), 
        display_information_during_modeling_run::Bool=false,
        include_additional_outputs_into_the_combined_results_dictionary::Bool=false,
        fault_analysis::Dict=Dict(),
        allow_bus_voltage_violations::Bool=false,
        bus_per_unit_voltage_target_upper_bound::Real=1.05,
        bus_per_unit_voltage_target_lower_bound::Real=0.95,
        cost_per_voltage_violation_per_timestep::Real=1000,
        allow_line_flow_constraint_violations::Bool=false,
        allowed_line_flow_fraction_increase::Real=0.1,
        line_flow_violation_cost::Real=100,
        allow_transformer_power_violation::Bool=false,
        transformer_power_variation_allowance_fraction::Real=0.75,
        cost_per_transformer_power_violation::Real=1000,
        allow_dropped_load_in_main_optimization::Bool=false,
        cost_per_kwh_dropped_load::Real=100,
        run_Xpress_model_presolve::Bool=true,  
        run_IIS_on_nonoptimal_models::Bool=false,
        load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method::Array=[],
        )
    
    if generate_same_pv_production_profile_for_each_node

        pv_power_production_factor_series, ambient_temp_celcius = REopt.call_pvwatts_api(pv_inputs_for_standardized_pv_production_profile["latitude"], 
                                                                                        pv_inputs_for_standardized_pv_production_profile["longitude"]; 
                                                                                        tilt= pv_inputs_for_standardized_pv_production_profile["tilt"], 
                                                                                        azimuth= pv_inputs_for_standardized_pv_production_profile["azimuth"], 
                                                                                        module_type= pv_inputs_for_standardized_pv_production_profile["module_type"], 
                                                                                        array_type= pv_inputs_for_standardized_pv_production_profile["array_type"], 
                                                                                        losses= pv_inputs_for_standardized_pv_production_profile["losses"], 
                                                                                        dc_ac_ratio= pv_inputs_for_standardized_pv_production_profile["dc_ac_ratio"],
                                                                                        gcr= pv_inputs_for_standardized_pv_production_profile["gcr"], 
                                                                                        inv_eff= 100 * pv_inputs_for_standardized_pv_production_profile["inv_eff_fraction"], 
                                                                                        timeframe="hourly", 
                                                                                        radius=0, 
                                                                                        time_steps_per_hour=time_steps_per_hour)

        for node in collect(1:length(REopt_inputs_list))
            if "PV" in keys(REopt_inputs_list[node])
                if "production_factor_series" in keys(REopt_inputs_list[node]["PV"])
                    # do nothing because the power_factor_series is already defined
                else
                    REopt_inputs_list[node]["PV"]["production_factor_series"] = pv_power_production_factor_series
                end
            end
        end
    end
    
    if allow_bus_voltage_violations
        @warn "Setting the per unit phase voltage upper bound, phase voltage lower bound, and neutral voltage upper bound to 3, 0, and 3, respectively, for the PMD inputs because allow_bus_voltage_violations is set to true"
        
        bus_phase_voltage_upper_bound_per_unit = 3.0
        bus_phase_voltage_lower_bound_per_unit = 0.0
        bus_neutral_voltage_upper_bound_per_unit = 3.0
    end     

    # Check that none of the resilience scenarios use overlapping timesteps
    if !isempty(resilience_scenarios)
        resilience_events_timesteps = []
        for (i, resilience_scenario) in resilience_scenarios
            timesteps = FlattenTimeSteps(resilience_scenario["applicable_timesteps_in_optimization"])
            if !isdisjoint(timesteps, resilience_events_timesteps)
                throw(@error("The applicable_timesteps_in_optimization should not overlap between resilience scenarios. $(i) does not meet that requirement."))
            end
            append!(resilience_events_timesteps, timesteps)
        end
    end

    # Construct dictionary of timesteps for when switches are open or closed
    model_switches = false
    switch_open_timesteps = Dict{Any, Vector{Int}}()
    switch_closed_timesteps = Dict{Any, Vector{Int}}()
    
    # Assign the default switch positions
    for (switch, position) in default_position_of_switches
        model_switches = true
        if default_position_of_switches[switch] == "open"
            switch_open_timesteps[switch] = collect(1:Int(time_steps_per_hour*8760))
            switch_closed_timesteps[switch] = Int[]
        elseif default_position_of_switches[switch] == "closed"
            switch_open_timesteps[switch] = Int[]
            switch_closed_timesteps[switch] = collect(1:Int(time_steps_per_hour*8760))
        else
            throw(@error("The value of the default switch position for switch $(switch) must be open or closed."))
        end
    end
    
    # Modify the switch positions based on switch operations defined in the resilience scenarios
    for (i, resilience_scenario) in resilience_scenarios
        resilience_scenario_timesteps = FlattenTimeSteps(resilience_scenario["applicable_timesteps_in_optimization"])
        
        for (switch, switch_position) in get(resilience_scenario, "non_default_switch_modes", Dict())
            if !(switch_position in ["open","closed"])
                throw(@error("The input for non_default_switch_modes for $(switch) must be the strings open or closed."))
            end
            if !(switch in keys(default_position_of_switches))
                throw(@error("Switch $(switch) is not defined in the default_position_of_switches input."))
            end
            if default_position_of_switches[switch] == resilience_scenario["non_default_switch_modes"][switch]
                throw(@error("For switch $(switch), the non_default and default positions were both set to $(default_position_of_switches[switch])"))
            end
            if resilience_scenario["non_default_switch_modes"][switch] == "open"
                switch_open_timesteps[switch] = sort(union(switch_open_timesteps[switch], resilience_scenario_timesteps))
                switch_closed_timesteps[switch] = setdiff(switch_closed_timesteps[switch], resilience_scenario_timesteps)
            elseif resilience_scenario["non_default_switch_modes"][switch] == "closed"
                switch_open_timesteps[switch] = setdiff(switch_open_timesteps[switch], resilience_scenario_timesteps)
                switch_closed_timesteps[switch] = sort(union(switch_closed_timesteps[switch], resilience_scenario_timesteps))
            end
        end
        
    end
    

    # Warn if the switches are open (Switches_Open == true) during a time step that is not modeled with PMD or the simple power balance model
    if apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD == false
        for (switch, switch_open_timesteps) in switch_open_timesteps
            flattened_PMD_timesteps =  FlattenTimeSteps(PMD_time_steps)
            if !issubset(switch_open_timesteps, flattened_PMD_timesteps)
                @warn "The switches were defined as open during a time period when the PMD model and simple power balance model are not applied"
                break
            end
        end
    end

    if battery_min_soc_fraction_during_grid_resilience_events > battery_min_soc_fraction_not_during_resilience_events
        throw(@error("The code is currently not compatible with the battery_min_soc_fraction_during_grid_resilience_events being higher than battery_min_soc_fraction_not_during_resilience_events."))
    end

    for (node_index, node_inputs) in enumerate(REopt_inputs_list)
        for thermal_storage_name in ["HotThermalStorage", "ColdThermalStorage", "HighTempThermalStorage"]
            if thermal_storage_name in keys(node_inputs)
                throw(@error("The REopt inputs at position $(node_index) of REopt_inputs_list include $(thermal_storage_name), but thermal storage is not supported in the multinode model. Please remove it from the REopt inputs."))
            end
        end
    end

    all_timesteps = collect(1:Int(8760 * time_steps_per_hour))
    
    grid_outage_timesteps = sort(unique(intersect(all_timesteps, GridOutageTimeStepsFromResilienceScenarios(resilience_scenarios))))

    grid_available_timesteps = setdiff(all_timesteps, grid_outage_timesteps)

    # The grid-available time steps within battery_recharge_hours_after_grid_outage after the end of an outage, when the battery is allowed to recharge
    # ----- Start of code generated with the assistance of AI
    if battery_recharge_hours_after_grid_outage < 0
        throw(@error("The battery_recharge_hours_after_grid_outage input must not be negative."))
    end
    recharge_window_time_steps = round(Int, battery_recharge_hours_after_grid_outage * time_steps_per_hour)
    battery_recharge_timesteps_after_grid_outage = Int[]
    for outage_time_step in grid_outage_timesteps
        append!(battery_recharge_timesteps_after_grid_outage, (outage_time_step + 1):(outage_time_step + recharge_window_time_steps))
    end
    battery_recharge_timesteps_after_grid_outage = sort(intersect(grid_available_timesteps, battery_recharge_timesteps_after_grid_outage))
    # ----- End of code generated with the assistance of AI

    new(
        bus_coordinates,
        PMD_network_input,
        multinode_type,
        model_type,
        model_subtype,
        run_BAU_case,
        optimizer,
        optimizer_tolerance,
        log_solver_output_to_console,
        PMD_time_steps,
        apply_simple_power_balance_model_to_timesteps_that_do_not_use_PMD,
        REopt_inputs_list,
        number_of_phases,
        bus_phase_voltage_lower_bound_per_unit,
        bus_phase_voltage_upper_bound_per_unit,
        bus_neutral_voltage_upper_bound_per_unit,
        facilitymeter_node,
        substation_node,
        substation_line,
        allow_export_beyond_substation,
        substation_export_limit,
        substation_import_limit,
        external_reactive_power_support_per_phase_maximum_kvar,
        model_line_upgrades,
        line_upgrade_options, 
        model_transformer_upgrades,
        transformer_upgrade_options,
        default_position_of_switches,
        resilience_scenarios,
        run_resilience_simulator,
        allow_dropped_load,
        resilience_simulator_generator_gallons_per_kwh,
        critical_load_method,
        critical_load_fraction,
        critical_load_timeseries,
        number_of_resilience_events_to_simulate,
        time_steps_per_hour,
        generator_fuel_gallon_available,
        generators_only_run_during_grid_outage,
        battery_min_soc_fraction_not_during_resilience_events,
        battery_min_soc_fraction_during_grid_resilience_events,
        battery_recharge_hours_after_grid_outage,
        generate_dictionary_for_plotting,
        number_of_plots_from_resilience_simulator,
        generate_same_pv_production_profile_for_each_node,
        pv_inputs_for_standardized_pv_production_profile, 
        display_information_during_modeling_run,
        include_additional_outputs_into_the_combined_results_dictionary,
        fault_analysis,
        allow_bus_voltage_violations,
        bus_per_unit_voltage_target_upper_bound,
        bus_per_unit_voltage_target_lower_bound,
        cost_per_voltage_violation_per_timestep,
        allow_line_flow_constraint_violations,
        allowed_line_flow_fraction_increase,
        line_flow_violation_cost,
        allow_transformer_power_violation,
        transformer_power_variation_allowance_fraction,
        cost_per_transformer_power_violation,
        allow_dropped_load_in_main_optimization,
        cost_per_kwh_dropped_load,
        run_Xpress_model_presolve,  
        run_IIS_on_nonoptimal_models,
        load_profiles_for_resilience_sim_if_using_the_critical_load_fraction_method,
        grid_available_timesteps,
        grid_outage_timesteps,
        battery_recharge_timesteps_after_grid_outage,
        model_switches,
        switch_open_timesteps,
        switch_closed_timesteps
    )
   
    end
end


function FlattenTimeSteps(time_steps)
    # This function was generated with the assistance of AI.
    # Converts time steps that are entered as a number, a vector, a range, or nested vectors/ranges (such as [vcat(1:3, 7:9)]) into one vector of integers
    if time_steps isa Number
        return [Int(time_steps)]
    end
    return reduce(vcat, [FlattenTimeSteps(t) for t in time_steps]; init = Int[])
end


function GridOutageTimeStepsFromResilienceScenarios(resilience_scenarios)
    # This function was generated with the assistance of AI.
    # The time steps of the grid outages that are modeled in the optimization
    time_steps = Int[]
    for scenario in values(resilience_scenarios)
        if get(scenario, "substation_outage", false) == true
            append!(time_steps, FlattenTimeSteps(get(scenario, "applicable_timesteps_in_optimization", Int[])))
        end
    end
    return sort(unique(time_steps))
end

