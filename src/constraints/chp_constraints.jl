# REopt®, Copyright (c) Alliance for Energy Innovation, LLC. See also https://github.com/NatLabRockies/REopt.jl/blob/master/LICENSE.
"""
    add_chp_gas_interconnection_constraints(m, p; _n="")

Used by add_chp_constraints to model limits of the gas distribution system:
- Each CHP's fuel use is limited to `gas_flow_limit_mmbtu_per_hour` (skipped for the default, effectively unlimited, value).
- A single gas interconnection cost is incurred if any new CHP capacity is purchased. The binary `binGasInterconnection`
  is forced to 1 whenever any CHP `dvPurchaseSize` is positive, and the cost is the largest `interconnection_cost` across CHPs.
Defines `m[:GasInterconnectionCost]` (zero if no interconnection cost is input).
"""
function add_chp_gas_interconnection_constraints(m, p; _n="")
    for t in p.techs.chp
        gas_flow_limit = p.chp_params[t][:gas_flow_limit_mmbtu_per_hour]
        if gas_flow_limit < CHP_NO_GAS_FLOW_LIMIT_MMBTU_PER_HOUR
            # dvFuelUsage is in kWh per time step
            @constraint(m, [ts in p.time_steps],
                m[Symbol("dvFuelUsage"*_n)][t, ts] <= gas_flow_limit * KWH_PER_MMBTU * p.hours_per_time_step
            )
        end
    end

    interconnection_cost = maximum(p.chp_params[t][:interconnection_cost] for t in p.techs.chp)
    if interconnection_cost > 0.0
        @warn "Adding binary variable to model the CHP gas interconnection cost."
        dv = "binGasInterconnection"*_n
        m[Symbol(dv)] = @variable(m, binary=true, base_name=dv)
        # Big-M uses the maximum new capacity that can be purchased for each CHP
        @constraint(m, [t in p.techs.chp],
            m[Symbol("dvPurchaseSize"*_n)][t] <= (p.max_sizes[t] - p.existing_sizes[t]) * m[Symbol(dv)]
        )
        m[Symbol("GasInterconnectionCost"*_n)] = @expression(m,
            p.third_party_factor * interconnection_cost * m[Symbol(dv)]
        )
    else
        m[Symbol("GasInterconnectionCost"*_n)] = 0.0
    end
    return nothing
end

function add_chp_fuel_burn_constraints(m, p; _n="")
    # Fuel cost. Dual-fuel CHPs (fuel switch or capacity-limited-with-fuel2_type) are excluded here
    # and their cost contributions are added by add_chp_dual_fuel_constraints instead, since they use
    # fuel 2 pricing/escalation for some portion of their fuel use.
    dual_fuel_special_chps = union(chp_names_with_fuel_switch(p), chp_names_with_capacity_limited_dual_fuel(p))
    default_fuel_cost_chps = setdiff(p.techs.chp, dual_fuel_special_chps)
    m[:TotalCHPFuelCosts] = @expression(m,
        sum(p.pwf_fuel[t] * m[:dvFuelUsage][t, ts] * p.fuel_cost_per_kwh[t][ts] for t in default_fuel_cost_chps, ts in p.time_steps)
    )
    
    # Loop through each CHP and add constraints with tech-specific parameters
    for t in p.techs.chp
        # Fuel burn slope and intercept for this specific CHP
        fuel_burn_slope, fuel_burn_intercept = fuel_slope_and_intercept(; 
            electric_efficiency_full_load = p.chp_params[t][:electric_efficiency_full_load], 
            electric_efficiency_half_load = p.chp_params[t][:electric_efficiency_half_load], 
            fuel_higher_heating_value_kwh_per_unit=1
        )

        # Conditionally add dvFuelBurnYIntercept if coefficient fuel_burn_intercept is greater than ~zero
        if abs(fuel_burn_intercept) > 1.0E-7
            if !haskey(m, Symbol("dvFuelBurnYIntercept"*_n))
                dv = "dvFuelBurnYIntercept"*_n
                m[Symbol(dv)] = @variable(m, [p.techs.chp, p.time_steps], base_name=dv)
            end

            #Constraint (1c1): Total Fuel burn for CHP **with** y-intercept fuel burn and supplementary firing
            @constraint(m, [ts in p.time_steps],
                m[Symbol("dvFuelUsage"*_n)][t,ts]  == p.hours_per_time_step * (
                    m[Symbol("dvFuelBurnYIntercept"*_n)][t,ts] +
                    p.production_factor[t,ts] * fuel_burn_slope * m[Symbol("dvRatedProduction"*_n)][t,ts] +
                    m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts] / p.chp_params[t][:supplementary_firing_efficiency]
                )
            )
            #Constraint (1d): Y-intercept fuel burn for CHP
            @constraint(m, [ts in p.time_steps],
                        fuel_burn_intercept * m[Symbol("dvSize"*_n)][t] - p.max_sizes[t] * 
                        (1-m[Symbol("binCHPIsOnInTS"*_n)][t,ts])  <= m[Symbol("dvFuelBurnYIntercept"*_n)][t,ts]
                        )
        else
            #Constraint (1c2): Total Fuel burn for CHP **without** y-intercept fuel burn
            @constraint(m, [ts in p.time_steps],
                m[Symbol("dvFuelUsage"*_n)][t,ts]  == p.hours_per_time_step * (
                    p.production_factor[t,ts] * fuel_burn_slope * m[Symbol("dvRatedProduction"*_n)][t,ts] +
                    m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts] / p.chp_params[t][:supplementary_firing_efficiency]
                )
            )
        end
    end
end

function add_chp_thermal_production_constraints(m, p; _n="")
    # Loop through each CHP and add constraints with tech-specific thermal production parameters
    for t in p.techs.chp
        # Thermal production slope and intercept for this specific CHP
        thermal_prod_full_load = 1.0 / p.chp_params[t][:electric_efficiency_full_load] * p.chp_params[t][:thermal_efficiency_full_load]  # [kWt/kWe]
        thermal_prod_half_load = 0.5 / p.chp_params[t][:electric_efficiency_half_load] * p.chp_params[t][:thermal_efficiency_half_load]   # [kWt/kWe]
        thermal_prod_slope = (thermal_prod_full_load - thermal_prod_half_load) / (1.0 - 0.5)  # [kWt/kWe]
        thermal_prod_intercept = thermal_prod_full_load - thermal_prod_slope * 1.0  # [kWt/kWe_rated]

        # Conditionally add dvHeatingProductionYIntercept if coefficient thermal_prod_intercept is greater than ~zero
        if abs(thermal_prod_intercept) > 1.0E-7
            if !haskey(m, Symbol("dvHeatingProductionYIntercept"*_n))
                dv = "dvHeatingProductionYIntercept"*_n
                m[Symbol(dv)] = @variable(m, [p.techs.chp, p.time_steps], base_name=dv)
            end

            #Constraint (2a-1): Upper Bounds on Thermal Production Y-Intercept
            @constraint(m, [ts in p.time_steps],
                m[Symbol("dvHeatingProductionYIntercept"*_n)][t,ts] <= thermal_prod_intercept * m[Symbol("dvSize"*_n)][t]
            )
            # Constraint (2a-2): Upper Bounds on Thermal Production Y-Intercept
            @constraint(m, [ts in p.time_steps],
                m[Symbol("dvHeatingProductionYIntercept"*_n)][t,ts] <= thermal_prod_intercept * p.max_sizes[t] 
                * m[Symbol("binCHPIsOnInTS"*_n)][t,ts]
            )
            #Constraint (2b): Lower Bounds on Thermal Production Y-Intercept
            @constraint(m, [ts in p.time_steps],
                m[Symbol("dvHeatingProductionYIntercept"*_n)][t,ts] >= thermal_prod_intercept * m[Symbol("dvSize"*_n)][t] 
                - thermal_prod_intercept * p.max_sizes[t] * (1 - m[Symbol("binCHPIsOnInTS"*_n)][t,ts])
            )
            # Constraint (2c): Thermal Production of CHP
            @constraint(m, [ts in p.time_steps],
            sum(m[Symbol("dvHeatingProduction"*_n)][t,q,ts] for q in p.heating_loads) ==
                thermal_prod_slope * p.production_factor[t,ts] * m[Symbol("dvRatedProduction"*_n)][t,ts] 
                + m[Symbol("dvHeatingProductionYIntercept"*_n)][t,ts] +
                m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts]
            )
        else
            @constraint(m, [ts in p.time_steps],
                sum(m[Symbol("dvHeatingProduction"*_n)][t,q,ts] for q in p.heating_loads) ==
                thermal_prod_slope * p.production_factor[t,ts] * m[Symbol("dvRatedProduction"*_n)][t,ts] +
                m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts]
            )        
        end
    end
end

"""
    chp_eligible_heating_load(p, t)

Returns the names of the heating loads which CHP `t` is allowed to serve, along with the
    time-series sum of those loads [kW].
"""
function chp_eligible_heating_load(p, t)
    chp = p.s.chps[findfirst(c -> c.name == t, p.s.chps)]
    heating_load_names = String[]
    eligible_load_kw = zeros(length(p.time_steps))
    for (can_serve, heating_load) in [
        (chp.can_serve_dhw, "DomesticHotWater"),
        (chp.can_serve_space_heating, "SpaceHeating"),
        (chp.can_serve_process_heat, "ProcessHeat")
    ]
        if can_serve && heating_load in p.heating_loads
            push!(heating_load_names, heating_load)
            eligible_load_kw .+= p.heating_loads_kw[heating_load]
        end
    end
    return heating_load_names, eligible_load_kw
end

"""
    add_chp_supplementary_firing_constraints(m, p; _n="")

Used by add_chp_constraints to add supplementary firing constraints if 
    p.chp_params[t][:supplementary_firing_max_ratio] > 1.0 to add CHP supplementary firing operating constraints.
    Else, the supplementary firing dispatch and size decision variables are set to zero.
"""
function add_chp_supplementary_firing_constraints(m, p; _n="")
    for t in p.techs.chp
        p.chp_params[t][:supplementary_firing_max_ratio] <= 1.0 && continue

        thermal_prod_full_load = 1.0 / p.chp_params[t][:electric_efficiency_full_load] * p.chp_params[t][:thermal_efficiency_full_load]  # [kWt/kWe]
        thermal_prod_half_load = 0.5 / p.chp_params[t][:electric_efficiency_half_load] * p.chp_params[t][:thermal_efficiency_half_load]   # [kWt/kWe]
        thermal_prod_slope = (thermal_prod_full_load - thermal_prod_half_load) / (1.0 - 0.5)  # [kWt/kWe]
        thermal_prod_intercept = thermal_prod_full_load - thermal_prod_slope * 1.0  # [kWt/kWe_rated]

        # Enforce supplementary firing max ratio against CHP unfired full-load thermal capacity.
        @constraint(m,
                    m[Symbol("dvSupplementaryFiringSize"*_n)][t] <=
                    (p.chp_params[t][:supplementary_firing_max_ratio] - 1.0) *
                    (thermal_prod_slope + thermal_prod_intercept) *
                    m[Symbol("dvSize"*_n)][t]
                    )

        # dvSupplementaryFiringSize[t] is the max incremental thermal output (kWt) that
        # supplementary firing can add on top of unfired CHP production; the per-timestep
        # bound scales that capacity by the production factor.
        @constraint(m, [ts in p.time_steps],
                    m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts] <=
                    p.production_factor[t,ts] * m[Symbol("dvSupplementaryFiringSize"*_n)][t]
                    )

        if solver_is_compatible_with_indicator_constraints(p.s.settings.solver_name)
            # Constrain lower limit of 0 if CHP tech is off. CHP.min_turn_down_fraction is required to
            # be greater than zero when supplementary firing is enabled (see the CHP constructor), so
            # binCHPIsOnInTS can only be 1 when the prime mover is producing at least its minimum
            # turndown output, and supplementary firing cannot run without the prime mover.
            @constraint(m, [ts in p.time_steps],
                    !m[Symbol("binCHPIsOnInTS"*_n)][t,ts] => {m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts] <= 0.0}
                    )
        else
            # Indicator constraints are unavailable with this solver, so use an equivalent big-M
            # bound (multiplied by binCHPIsOnInTS, which always exists when supplementary firing is
            # enabled) to force supplementary firing to 0 whenever CHP is off in a given timestep.
            max_supplementary_firing_size = maximum(chp_eligible_heating_load(p, t)[2])
            @constraint(m, [ts in p.time_steps],
                    m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts] <=
                        p.production_factor[t,ts] * max_supplementary_firing_size * m[Symbol("binCHPIsOnInTS"*_n)][t,ts]
                    )
        end
    end
end

function add_binCHPIsOnInTS_constraints(m, p; _n="")
    # Force rated production to zero when the CHP is off in every timestep.
    @constraint(m, [t in p.techs.chp, ts in p.time_steps],
        m[Symbol("dvRatedProduction"*_n)][t, ts] <= p.max_sizes[t] * m[Symbol("binCHPIsOnInTS"*_n)][t, ts]
    )

    # Force binCHPIsOnInTS to zero unless the CHP is actually producing, because the "on" state
    # drives hourly O&M, fuel/thermal y-intercepts, operating reserve eligibility, and supplementary
    # firing. This is enforced during grid availability, or across all off-grid timesteps.
    min_turn_down_time_steps = p.s.settings.off_grid_flag ? p.time_steps_without_grid : p.time_steps_with_grid
    @constraint(m, [t in p.techs.chp, ts in min_turn_down_time_steps],
        p.chp_params[t][:min_turn_down_fraction] * m[Symbol("dvSize"*_n)][t] - m[Symbol("dvRatedProduction"*_n)][t, ts] <=
        p.max_sizes[t] * (1 - m[Symbol("binCHPIsOnInTS"*_n)][t, ts])
    )
end


function add_chp_rated_prod_constraint(m, p; _n="")
    @constraint(m, [t in p.techs.chp, ts in p.time_steps],
        m[Symbol("dvSize"*_n)][t] >= m[Symbol("dvRatedProduction"*_n)][t, ts]
    )
end


function add_chp_ramp_rate_constraints(m, p; _n="")
    # Ramp rate constraints limit how quickly CHP production can change between consecutive timesteps
    # Loop through each CHP and add constraints with tech-specific ramp rate parameters
    for t in p.techs.chp
        # Ramp up constraint
        @constraint(m, [ts in p.time_steps[2:end]],
            m[Symbol("dvRatedProduction"*_n)][t, ts] - m[Symbol("dvRatedProduction"*_n)][t, ts-1] <=
            p.chp_params[t][:ramp_rate_fraction_per_hour] * m[Symbol("dvSize"*_n)][t] / p.s.settings.time_steps_per_hour
        )
        
        # Ramp down constraint
        @constraint(m, [ts in p.time_steps[2:end]],
            m[Symbol("dvRatedProduction"*_n)][t, ts-1] - m[Symbol("dvRatedProduction"*_n)][t, ts] <=
            p.chp_params[t][:ramp_rate_fraction_per_hour] * m[Symbol("dvSize"*_n)][t] / p.s.settings.time_steps_per_hour
        )
    end
end


"""
    add_chp_hourly_om_charges(m, p; _n="")

- add decision variable "dvOMByHourBySizeCHP"*_n for the hourly CHP operations and maintenance costs
- add the cost to TotalPerUnitHourOMCosts
"""
function add_chp_hourly_om_charges(m, p; _n="")
    dv = "dvOMByHourBySizeCHP"*_n
    m[Symbol(dv)] = @variable(m, [p.techs.chp, p.time_steps], base_name=dv, lower_bound=0)

    for t in p.techs.chp
        # Find the CHP object for this tech to get om_cost_per_hr_per_kw_rated
        chp_idx = findfirst(chp -> chp.name == t, p.s.chps)
        om_cost_per_hr_per_kw = p.s.chps[chp_idx].om_cost_per_hr_per_kw_rated
        
        #Constraint CHP-hourly-om-a: om per hour, per time step >= per_unit_size_cost * size for when on, >= zero when off
        @constraint(m, [ts in p.time_steps],
            om_cost_per_hr_per_kw * m[Symbol("dvSize"*_n)][t] -
            p.max_sizes[t] * om_cost_per_hr_per_kw * (1-m[Symbol("binCHPIsOnInTS"*_n)][t,ts])
                <= m[Symbol("dvOMByHourBySizeCHP"*_n)][t, ts]
        )
        #Constraint CHP-hourly-om-b: om per hour, per time step <= per_unit_size_cost * size for each hour
        @constraint(m, [ts in p.time_steps],
            om_cost_per_hr_per_kw * m[Symbol("dvSize"*_n)][t]
                >= m[Symbol("dvOMByHourBySizeCHP"*_n)][t, ts]
        )
        #Constraint CHP-hourly-om-c: om per hour, per time step <= zero when off, <= per_unit_size_cost*max_size
        @constraint(m, [ts in p.time_steps],
            p.max_sizes[t] * om_cost_per_hr_per_kw * m[Symbol("binCHPIsOnInTS"*_n)][t,ts]
                >= m[Symbol("dvOMByHourBySizeCHP"*_n)][t, ts]
        )
    end
    
    m[:TotalHourlyCHPOMCosts] = @expression(m, p.third_party_factor * p.pwf_om * 
    sum(m[Symbol(dv)][t, ts] * p.hours_per_time_step for t in p.techs.chp, ts in p.time_steps))
    nothing
end

"""
    add_chp_to_absorption_chiller_only_constraints(m, p; _n="")

Used in the function add_chp_constraints to add constraints that restrict heat output of CHP to only serve absorption chiller  
load or send to waste in dispatch.
"""
function add_chp_to_absorption_chiller_only_constraints(m, p; _n="")
    monthly_timesteps = get_monthly_time_steps(p.s.electric_load.year; time_steps_per_hour=p.s.settings.time_steps_per_hour)
    chp_with_ac_only = filter(chp -> chp.serve_absorption_chiller_only, p.s.chps)

    for chp in chp_with_ac_only
        for mth in chp.months_serving_absorption_chiller_only
            @constraint(m, [q in [p.s.absorption_chiller.heating_load_input], ts in monthly_timesteps[mth]],
                m[Symbol("dvProductionToWaste"*_n)][chp.name,q,ts] +
                m[Symbol("dvHeatToAbsorptionChiller"*_n)][chp.name,q,ts] ==
                m[Symbol("dvHeatingProduction"*_n)][chp.name,q,ts]
            )
            # During restricted months, this CHP cannot serve other heating loads.
            for q in setdiff(p.heating_loads, [p.s.absorption_chiller.heating_load_input])
                for ts in monthly_timesteps[mth]
                    fix(m[Symbol("dvHeatToAbsorptionChiller"*_n)][chp.name,q,ts], 0.0, force=true)
                    fix(m[Symbol("dvHeatingProduction"*_n)][chp.name,q,ts], 0.0, force=true)
                    fix(m[Symbol("dvProductionToWaste"*_n)][chp.name,q,ts], 0.0, force=true)
                end
            end
        end
    end
end


"""
    add_chp_electrical_load_following_constraints(m, p; _n="")

Used in function add_chp_constraints to add constraints that restrict output of CHP to serve full electrical load or 
run at capacity otherwise in dispatch (without regard to heat flows).
"""
function add_chp_electrical_load_following_constraints(m, p; _n="")
    load_following_chps = [chp.name for chp in p.s.chps if chp.follow_electrical_load]
    dv = "binCHPSizeExceedsElectricLoad"*_n
    m[Symbol(dv)] = @variable(m, [load_following_chps, p.time_steps], binary=true, base_name=dv)

    for t in load_following_chps
        max_diff_size_bigM = 2 * max(p.max_sizes[t], maximum(p.s.electric_load.loads_kw))
        # Identify timesteps where available CHP capacity exceeds electrical load.
        @constraint(m, [ts in p.time_steps],
            m[Symbol("binCHPSizeExceedsElectricLoad"*_n)][t,ts] >=
            (p.production_factor[t,ts] * p.levelization_factor[t] * m[Symbol("dvSize"*_n)][t] -
                p.s.electric_load.loads_kw[ts]) / max_diff_size_bigM
        )
        @constraint(m, [ts in p.time_steps],
            m[Symbol("binCHPSizeExceedsElectricLoad"*_n)][t,ts] <=
            1 - (p.s.electric_load.loads_kw[ts] -
                p.production_factor[t,ts] * p.levelization_factor[t] * m[Symbol("dvSize"*_n)][t]) / max_diff_size_bigM
        )
        # Require CHP production at available capacity when capacity does not exceed electric load;
        # relax the lower bound when capacity exceeds load.
        @constraint(m, [ts in p.time_steps],
            m[Symbol("dvRatedProduction"*_n)][t,ts] >=
            m[Symbol("dvSize"*_n)][t] -
            max_diff_size_bigM * m[Symbol("binCHPSizeExceedsElectricLoad"*_n)][t,ts]
        )
        # Enforce dispatch: grid purchase forced to 0 if this CHP's size exceeds load, i.e. CHP must
        # dispatch to load-follow after accounting for storage and other onsite resources.
        @constraint(m, [ts in p.time_steps],
            sum(m[Symbol("dvGridPurchase"*_n)][ts, tier] for tier in 1:p.s.electric_tariff.n_energy_tiers) <=
            max_diff_size_bigM * (1 - m[Symbol("binCHPSizeExceedsElectricLoad"*_n)][t,ts])
        )
    end
end

"""
    add_chp_heating_load_following_constraints(m, p; _n="")

Used in function add_chp_constraints to add constraints that restrict output of CHP to serve full eligible heating load or
run at capacity otherwise in dispatch (without regard to electrical flows).
"""
function add_chp_heating_load_following_constraints(m, p; _n="")
    load_following_chps = [chp for chp in p.s.chps if chp.follow_heating_load]
    load_following_chp_names = [chp.name for chp in load_following_chps]
    heating_loads_served_by_chp = Dict{String, Vector{String}}()
    chp_eligible_heat_load = Dict{String, Vector{Float64}}()
    thermal_prod_slope = Dict{String, Float64}()
    thermal_prod_intercept = Dict{String, Float64}()
    max_thermal_coeff = Dict{String, Vector{Float64}}()
    max_diff_size_bigM = Dict{String, Float64}()
    has_y_intercept = haskey(m, Symbol("dvHeatingProductionYIntercept"*_n))

    for chp in load_following_chps
        t = chp.name
        heating_loads_served_by_chp[t], chp_eligible_heat_load[t] = chp_eligible_heating_load(p, t)

        thermal_prod_full_load = chp.thermal_efficiency_full_load / chp.electric_efficiency_full_load
        thermal_prod_half_load = 0.5 * chp.thermal_efficiency_half_load / chp.electric_efficiency_half_load
        thermal_prod_slope[t] = (thermal_prod_full_load - thermal_prod_half_load) / 0.5
        thermal_prod_intercept[t] = thermal_prod_full_load - thermal_prod_slope[t]
        # Thermal output per kW of rated electric size when the prime mover runs at capacity and
        # supplementary firing runs at its limit (see add_chp_supplementary_firing_constraints).
        # The supplementary firing limit scales the y-intercept term only when that variable is modeled.
        sup_ratio = max(p.chp_params[t][:supplementary_firing_max_ratio], 1.0)
        sup_boosts_intercept = has_y_intercept && abs(thermal_prod_intercept[t]) > 1.0E-7
        max_thermal_coeff[t] = [
            p.production_factor[t,ts] > 0.0 ?
                sup_ratio * p.production_factor[t,ts] * thermal_prod_slope[t] +
                (sup_boosts_intercept ? 1.0 + (sup_ratio - 1.0) * p.production_factor[t,ts] : 1.0) *
                    thermal_prod_intercept[t] :
                0.0
            for ts in p.time_steps
        ]
        # TODO error check for negative max_thermal_coeff instead of just taking abs of each
        max_diff_size_bigM[t] = 2 * max(
            p.max_sizes[t] * maximum(abs, max_thermal_coeff[t]),
            maximum(chp_eligible_heat_load[t]),
            1.0
        )
    end

    dv = "binCHPSizeExceedsHeatingLoad"*_n
    m[Symbol(dv)] = @variable(
        m,
        [load_following_chp_names, p.time_steps],
        binary=true,
        base_name=dv
    )
    capacity = "CHPThermalCapacity"*_n
    m[Symbol(capacity)] = @expression(
        m,
        [t in load_following_chp_names, ts in p.time_steps],
        max_thermal_coeff[t][ts] * m[Symbol("dvSize"*_n)][t]
    )
    net_heat_output = "CHPNetHeatingOutput"*_n
    m[Symbol(net_heat_output)] = @expression(
        m,
        [t in load_following_chp_names, ts in p.time_steps],
        sum(
            m[Symbol("dvHeatingProduction"*_n)][t,q,ts] -
            m[Symbol("dvProductionToWaste"*_n)][t,q,ts]
            for q in heating_loads_served_by_chp[t]
        )
    )

    # Identify when CHP thermal capacity exceeds the eligible heating load.
    @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts] >=
        (
            m[Symbol(capacity)][t,ts] -
            chp_eligible_heat_load[t][ts]
        ) / max_diff_size_bigM[t]
    )
    @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts] <=
        1 - (
            chp_eligible_heat_load[t][ts] -
            m[Symbol(capacity)][t,ts]
        ) / max_diff_size_bigM[t]
    )

    # Force net CHP heat output (after waste) to equal the lower of eligible load and available capacity.
    @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol(net_heat_output)][t,ts] >=
        m[Symbol(capacity)][t,ts] - max_diff_size_bigM[t] * m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts]
    )
    @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol(net_heat_output)][t,ts] <=
        m[Symbol(capacity)][t,ts] + max_diff_size_bigM[t] * m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts]
    )
    @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol(net_heat_output)][t,ts] >=
        chp_eligible_heat_load[t][ts] - max_diff_size_bigM[t] * (1 - m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts])
    )
    @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol(net_heat_output)][t,ts] <=
        chp_eligible_heat_load[t][ts] + max_diff_size_bigM[t] * (1 - m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts])
    )

    # If unfired thermal capacity is below load, run the prime mover at capacity.
    # Supplementary thermal production remains available only as incremental heat.
    rated_prod_con = "CHPHeatingLoadFollowingRatedProductionCon"*_n
    m[Symbol(rated_prod_con)] = @constraint(m, [t in load_following_chp_names, ts in p.time_steps],
        m[Symbol("dvRatedProduction"*_n)][t,ts] >=
        m[Symbol("dvSize"*_n)][t] -
        p.max_sizes[t] * m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts]
    )

    if "ExistingBoiler" in p.techs.boiler
        for t in load_following_chp_names
            @constraint(m, [ts in p.time_steps],
                sum(m[Symbol("dvHeatingProduction"*_n)]["ExistingBoiler",q,ts] for q in heating_loads_served_by_chp[t]) <=
                chp_eligible_heat_load[t][ts] - m[Symbol(net_heat_output)][t,ts]
            )
            @constraint(m, [q in heating_loads_served_by_chp[t], ts in p.time_steps],
                m[Symbol("dvHeatingProduction"*_n)]["ExistingBoiler",q,ts] <=
                max_diff_size_bigM[t] *
                (1 - m[Symbol("binCHPSizeExceedsHeatingLoad"*_n)][t,ts])
            )
        end
    end
end



"""
    add_chp_constraints(m, p; _n="")

Used in src/reopt.jl to add_chp_constraints if !isempty(p.techs.chp) to add CHP operating constraints and 
cost expressions.
"""
function add_chp_constraints(m, p; _n="")   
    # Check if binary variable is needed by evaluating any CHP's parameters
    # Binary is needed if any CHP has non-zero intercepts, min_turn_down, or hourly O&M
    binary_needed = false
    for t in p.techs.chp
        # Calculate fuel burn slopes/intercepts for this CHP
        fuel_burn_slope, fuel_burn_intercept = fuel_slope_and_intercept(; 
            electric_efficiency_full_load = p.chp_params[t][:electric_efficiency_full_load], 
            electric_efficiency_half_load = p.chp_params[t][:electric_efficiency_half_load], 
            fuel_higher_heating_value_kwh_per_unit=1
        )
        
        # Calculate thermal production slopes/intercepts for this CHP
        thermal_prod_full_load = 1.0 / p.chp_params[t][:electric_efficiency_full_load] * p.chp_params[t][:thermal_efficiency_full_load]
        thermal_prod_half_load = 0.5 / p.chp_params[t][:electric_efficiency_half_load] * p.chp_params[t][:thermal_efficiency_half_load]
        thermal_prod_slope = (thermal_prod_full_load - thermal_prod_half_load) / (1.0 - 0.5)
        thermal_prod_intercept = thermal_prod_full_load - thermal_prod_slope * 1.0
        
        # Check if this CHP needs binary variables
        chp_idx = findfirst(chp -> chp.name == t, p.s.chps)
        if (abs(fuel_burn_intercept) > 1.0E-7) || 
           (abs(thermal_prod_intercept) > 1.0E-7) || 
           (p.chp_params[t][:min_turn_down_fraction] > 1.0E-7) ||
           (p.s.chps[chp_idx].om_cost_per_hr_per_kw_rated > 1.0E-7) ||
           (p.chp_params[t][:supplementary_firing_max_ratio] > 1.0)
            binary_needed = true
            break
        end
    end
    
    # Create binary variable if needed
    if binary_needed
        @warn """Adding binary variable binCHPIsOnInTS to model CHP. 
                    Some solvers are very slow with integer variables"""
        @variables m begin
            binCHPIsOnInTS[p.techs.chp, p.time_steps], Bin  # 1 If technology t is operating in time step; 0 otherwise
        end
    end
    
    m[:TotalHourlyCHPOMCosts] = 0
    m[:TotalCHPFuelCosts] = 0
    # Sum om_cost_per_kwh for each CHP tech
    m[:TotalCHPPerUnitProdOMCosts] = @expression(m, p.third_party_factor * p.pwf_om *
        sum(p.chp_params[t][:om_cost_per_kwh] * p.hours_per_time_step *
        m[:dvRatedProduction][t, ts] for t in p.techs.chp, ts in p.time_steps)
    )

    # These constraints are always needed
    add_chp_fuel_burn_constraints(m, p; _n=_n)
    add_chp_gas_interconnection_constraints(m, p; _n=_n)
    add_chp_thermal_production_constraints(m, p; _n=_n)
    add_chp_rated_prod_constraint(m, p; _n=_n)
    
    # The constraint is non-binding when the per-timestep ramp allowance is at least the CHP size.
    if any(p.chp_params[t][:ramp_rate_fraction_per_hour] < p.s.settings.time_steps_per_hour for t in p.techs.chp)
        add_chp_ramp_rate_constraints(m, p; _n=_n)
    end

    # These constraints are only needed if binary was created
    if binary_needed
        add_binCHPIsOnInTS_constraints(m, p; _n=_n)
        
        # Check if any CHP has hourly O&M charges
        if any(chp.om_cost_per_hr_per_kw_rated > 1.0E-7 for chp in p.s.chps)
            add_chp_hourly_om_charges(m, p; _n=_n)
        end
    end

    # Add supplementary firing constraints - function handles per-tech logic
    add_chp_supplementary_firing_constraints(m,p; _n=_n)
    
    # Fix supplementary firing variables to zero for CHPs without supplementary firing
    for t in p.techs.chp
        if p.chp_params[t][:supplementary_firing_max_ratio] <= 1.0
            fix(m[Symbol("dvSupplementaryFiringSize"*_n)][t], 0.0, force=true)
            for ts in p.time_steps
                fix(m[Symbol("dvSupplementaryThermalProduction"*_n)][t,ts], 0.0, force=true)
            end
        end
    end

    if !isempty(p.techs.absorption_chiller) && any(chp.serve_absorption_chiller_only for chp in p.s.chps)
        add_chp_to_absorption_chiller_only_constraints(m, p; _n=_n)
    end

    if any(chp.follow_electrical_load for chp in p.s.chps)
        add_chp_electrical_load_following_constraints(m, p; _n=_n)
    end

    if any(chp.follow_heating_load for chp in p.s.chps)
        add_chp_heating_load_following_constraints(m, p; _n=_n)
    end

    add_chp_dual_fuel_constraints(m, p; _n=_n)
end
