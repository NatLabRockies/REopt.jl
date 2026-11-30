


function add_variables!(m::JuMP.AbstractModel, ps::AbstractVector{REoptInputs{T}}) where T <: AbstractScenario
	
	dvs_idx_on_techs = String[
		"dvSize",
		"dvPurchaseSize",
	]
	dvs_idx_on_techs_time_steps = String[
        "dvCurtail",
		"dvRatedProduction",
	]
	dvs_idx_on_storagetypes = String[
		"dvStoragePower",
		"dvStorageEnergy"
	]
	dvs_idx_on_storagetypes_time_steps = String[
		"dvDischargeFromStorage"
	]
	
	for p in ps
		_n = string("_", p.s.site.node)
		for dv in dvs_idx_on_techs
			x = dv*_n
			m[Symbol(x)] = @variable(m, [p.techs.all], base_name=x, lower_bound=0)
		end

		for dv in dvs_idx_on_techs_time_steps
			x = dv*_n
			m[Symbol(x)] = @variable(m, [p.techs.all, p.time_steps], base_name=x, lower_bound=0)
		end

		for dv in dvs_idx_on_storagetypes
			x = dv*_n
			m[Symbol(x)] = @variable(m, [p.s.storage.types.elec], base_name=x, lower_bound=0)
		end

		for dv in dvs_idx_on_storagetypes_time_steps
			x = dv*_n
			m[Symbol(x)] = @variable(m, [p.s.storage.types.all, p.time_steps], base_name=x, lower_bound=0)
		end

		dv = "dvGridToStorage"*_n
		m[Symbol(dv)] = @variable(m, [p.s.storage.types.elec, p.time_steps], base_name=dv, lower_bound=0)

		dv = "dvGridPurchase"*_n
		m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, lower_bound=0)

		dv = "dvPeakDemandTOU"*_n
		m[Symbol(dv)] = @variable(m, [p.ratchets, 1], base_name=dv, lower_bound=0)

		dv = "dvPeakDemandMonth"*_n
		m[Symbol(dv)] = @variable(m, [p.months, 1], base_name=dv, lower_bound=0)

		dv = "dvProductionToStorage"*_n
		m[Symbol(dv)] = @variable(m, [p.s.storage.types.all, p.techs.all, p.time_steps], base_name=dv, lower_bound=0)

		dv = "dvStoredEnergy"*_n
		m[Symbol(dv)] = @variable(m, [p.s.storage.types.all, 0:p.time_steps[end]], base_name=dv, lower_bound=0)

		dv = "MinChargeAdder"*_n
		m[Symbol(dv)] = @variable(m, base_name=dv, lower_bound=0)

        if !isempty(p.s.electric_tariff.export_bins)
            dv = "dvProductionToGrid"*_n
            m[Symbol(dv)] = @variable(m, [p.techs.elec, p.s.electric_tariff.export_bins, p.time_steps], base_name=dv, lower_bound=0)
        end

		ex_name = "TotalTechCapCosts"*_n
		m[Symbol(ex_name)] = @expression(m, p.third_party_factor *
			sum( p.cap_cost_slope[t] * m[Symbol("dvPurchaseSize"*_n)][t] for t in p.techs.all ) 
		)

		ex_name = "TotalStorageCapCosts"*_n
		m[Symbol(ex_name)] = @expression(m, p.third_party_factor * 
			sum(p.s.storage.attr[b].net_present_cost_per_kw * m[Symbol("dvStoragePower"*_n)][b] for b in p.s.storage.types.elec)
			+ sum(p.s.storage.attr[b].net_present_cost_per_kwh * m[Symbol("dvStorageEnergy"*_n)][b] for b in p.s.storage.types.all)
		)

		if !isempty(p.s.storage.types.elec)
			for b in p.s.storage.types.elec
				if (p.s.storage.attr[b].installed_cost_constant != 0) || (p.s.storage.attr[b].replace_cost_constant != 0)
					@warn "Adding binary variable for the battery cost constant. Some solvers are slow with binaries."
					dv = "binIncludeStorageCostConstant"*_n
					m[Symbol(dv)] = @variable(m, [p.s.storage.types.elec], base_name=dv, binary=true)
					break # If one of the elec storages has a battery constant, then do not need to create another binIncludeStorageCostConstraint because by default the binIncludeStorageCostConstraint is index on all elec storage types
				end
			end

			for b in p.s.storage.types.elec
				if (p.s.storage.attr[b].installed_cost_constant != 0) || (p.s.storage.attr[b].replace_cost_constant != 0)
					add_to_expression!(m[Symbol(ex_name)], sum(p.s.storage.attr[b].net_present_cost_cost_constant * m[Symbol("binIncludeStorageCostConstant"*_n)][b] ))
				end
			end
		end

        # Add ElectricStorageCapCost and ElectricStorageOMCost expressions (like in reopt.jl)
        ex_name = "ElectricStorageCapCost"*_n
        m[Symbol(ex_name)] = @expression(m, 
            sum(p.s.storage.attr[b].installed_cost_per_kw * m[Symbol("dvStoragePower"*_n)][b] for b in p.s.storage.types.elec) +
            sum(p.s.storage.attr[b].installed_cost_per_kwh * m[Symbol("dvStorageEnergy"*_n)][b] for b in p.s.storage.types.elec)
        )
        # Add installed_cost_constant if needed
        if !isempty(p.s.storage.types.elec)
            for b in p.s.storage.types.elec
                if (p.s.storage.attr[b].installed_cost_constant != 0) || (p.s.storage.attr[b].replace_cost_constant != 0)
                    m[Symbol(ex_name)] = m[Symbol(ex_name)] + sum(p.s.storage.attr[b].installed_cost_constant * m[Symbol("binIncludeStorageCostConstant"*_n)][b])
                end
            end
        end

        ex_name_om = "ElectricStorageOMCost"*_n
        m[Symbol(ex_name_om)] = @expression(m,
            p.third_party_factor * p.pwf_om *
            sum(p.s.storage.attr[b].om_cost_fraction_of_installed_cost * m[Symbol("ElectricStorageCapCost"*_n)] for b in p.s.storage.types.elec)
        )		

		ex_name = "TotalPerUnitSizeOMCosts"*_n
		m[Symbol(ex_name)] = @expression(m, p.third_party_factor * p.pwf_om * 
			sum( p.om_cost_per_kw[t] * m[Symbol("dvSize"*_n)][t] for t in p.techs.all ) 
		)

        ex_name = "TotalPerUnitProdOMCosts"*_n
		m[Symbol(ex_name)] = 0
	
		add_elec_utility_expressions(m, p; _n=_n)

		# Existing HVAC Cost NOT hooked up for multi-node; this is a patch to avoid errors
		ex_name = "ExistingBoilerCost"*_n
		m[Symbol(ex_name)] = 0
		ex_name = "ExistingChillerCost"*_n
		m[Symbol(ex_name)] = 0
		
		if !isempty(p.techs.water_power)
			
			dv = "dvWaterVolume"*_n
			m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, lower_bound=0)

			dv = "dvWaterOutFlow"*_n
			m[Symbol(dv)] = @variable(m, [p.techs.water_power_turbines, p.time_steps], base_name=dv, lower_bound=0)

			dv = "binTurbineActive"*_n
			m[Symbol(dv)] = @variable(m, [p.techs.water_power_turbines, p.time_steps], base_name=dv, Bin)

			dv = "ReservoirHead"*_n
			m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, lower_bound=0)

			dv = "dvSpillwayWaterFlow"*_n
			m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, lower_bound=0)

			dv = "TurbinePowerGenerationMaximum"*_n
			m[Symbol(dv)] = @variable(m, [t in p.techs.water_power_turbines, ts in p.time_steps], base_name=dv, lower_bound=0)

			dv = "turbine_power_rating"*_n
			m[Symbol(dv)] = @variable(m, [t in p.techs.water_power_turbines], base_name=dv, lower_bound=0)
			
			dv = "dvWaterVolumeChange"*_n
			m[Symbol(dv)] = @variable(m, [ts in p.time_steps], base_name=dv, lower_bound=-100000 )
			

			if "downstream_reservoir" in p.s.water_storage

				dv = "dvPumpPowerInput"*_n
				m[Symbol(dv)] = @variable(m, [p.techs.water_power_pumps, p.time_steps], base_name=dv, lower_bound=0)

				dv = "dvPumpedWaterFlow"*_n
				m[Symbol(dv)] = @variable(m, [p.techs.water_power_pumps, p.time_steps], base_name=dv, lower_bound=0)

				dv = "binPumpingWaterActive"*_n
				m[Symbol(dv)] = @variable(m, [p.techs.water_power_pumps, p.time_steps], base_name=dv, Bin)

				dv = "binTurbineOrPump"*_n
				m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, Bin)

				dv = "dvPumpEfficiency"*_n
				m[Symbol(dv)] = @variable(m, [p.techs.water_power, p.time_steps], base_name=dv, lower_bound=0)

				dv = "PumpPowerInputMaximum"*_n
				m[Symbol(dv)] = @variable(m, [t in p.techs.water_power_pumps, ts in p.time_steps], base_name=dv, lower_bound=0)

				dv = "pump_power_rating"*_n
				m[Symbol(dv)] = @variable(m, [t in p.techs.water_power_pumps], base_name=dv, lower_bound=0)
				
				dv = "dvDownstreamReservoirCapacity"*_n
				m[Symbol(dv)] = @variable(m, base_name=dv, lower_bound=0)
			
				dv = "dvDownstreamReservoirNetWaterFlow"*_n
				m[Symbol(dv)] = @variable(m, [ts in p.time_steps], base_name=dv, lower_bound=-100000 )

				dv = "dvDownstreamReservoirWaterVolume"*_n
				m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, lower_bound=0)

				dv = "dvDownstreamReservoirWaterOutflow"*_n
				m[Symbol(dv)] = @variable(m, [p.time_steps], base_name=dv, lower_bound=0)

			end

			# Create an array of binary variable names for turbine or turbine and pumps
			dvs = []
			if !isempty(p.techs.water_power_pumps) && ("downstream_reservoir" in p.s.water_storage)
				dvs = ["binTurbineActive"*_n,"binPumpingWaterActive"*_n]
			else
				dvs = ["binTurbineActive"*_n]
			end

			if p.s.water_power.minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine > 1
				dv = "indicator_turbine_turn_off"*_n
				m[Symbol(dv)] = @variable(m, [t in p.techs.water_power_turbines, ts in p.time_steps],base_name=dv, Bin)
			end
			if p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_peak_individual_turbine_output > 1
				dv = "indicator_turn_down"*_n
				m[Symbol(dv)] = @variable(m, [t in p.techs.water_power_turbines, ts in p.time_steps], base_name=dv, Bin)	
			end
			if (p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_individual_turbine > 1) || (p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_individual_pump > 1)
				dv = "indicator_min_operating_time"*_n
				m[Symbol(dv)] = @variable(m, [t in p.techs.water_power, ts in p.time_steps, dv in dvs], base_name=dv, Bin)
			end

		end

		#################################  Objective Function   ########################################
		m[Symbol("Costs"*_n)] = @expression(m,
			#TODO: update in line with non-multinode version
			# Capital Costs
			m[Symbol("TotalTechCapCosts"*_n)] + m[Symbol("TotalStorageCapCosts"*_n)] +  m[Symbol("WaterStorageCapCosts"*_n)] +
			
			## Fixed O&M, tax deductible for owner
			m[Symbol("TotalPerUnitSizeOMCosts"*_n)] * (1 - p.s.financial.owner_tax_rate_fraction) +
	
			# Utility Bill, tax deductible for offtaker, including export benefit
			m[Symbol("TotalElecBill"*_n)] * (1 - p.s.financial.offtaker_tax_rate_fraction)
		);
    end
end


function build_reopt!(m::JuMP.AbstractModel, ps::AbstractVector{REoptInputs{T}}) where T <: AbstractScenario
    add_variables!(m, ps)
    m[:ObjectivePenalties] = 0.0
    @warn "Outages are not currently modeled in multinode mode."
    @warn "Diesel generators are not currently modeled in multinode mode."
	@warn "Emissions and renewable energy fractions are not currently modeling in multinode mode."
    for p in ps
        _n = string("_", p.s.site.node)

        for b in p.s.storage.types.all
            if p.s.storage.attr[b].max_kw == 0 || p.s.storage.attr[b].max_kwh == 0
                @constraint(m, [ts in p.time_steps], m[Symbol("dvStoredEnergy"*_n)][b, ts] == 0)
                @constraint(m, m[Symbol("dvStorageEnergy"*_n)][b] == 0)
                @constraint(m, m[Symbol("dvStoragePower"*_n)][b] == 0)
                @constraint(m, [t in p.techs.elec, ts in p.time_steps_with_grid],
                            m[Symbol("dvProductionToStorage"*_n)][b, t, ts] == 0)
                @constraint(m, [ts in p.time_steps], m[Symbol("dvDischargeFromStorage"*_n)][b, ts] == 0)
                @constraint(m, [ts in p.time_steps], m[Symbol("dvGridToStorage"*_n)][b, ts] == 0)
				if b in p.s.storage.types.elec
					if (p.s.storage.attr[b].installed_cost_constant != 0) || (p.s.storage.attr[b].replace_cost_constant != 0)
						@constraint(m, m[Symbol("binIncludeStorageCostConstant"*_n)][b] == 0)
					end
				end
            else
                add_storage_size_constraints(m, p, b; _n=_n)
                add_general_storage_dispatch_constraints(m, p, b; _n=_n)
				if b in p.s.storage.types.elec
					add_elec_storage_dispatch_constraints(m, p, b; _n=_n)
    				if (p.s.storage.attr[b].installed_cost_constant != 0) || (p.s.storage.attr[b].replace_cost_constant != 0)
						add_elec_storage_cost_constant_constraints(m, p, b; _n=_n)
					end
				elseif b in p.s.storage.types.hot
					add_hot_thermal_storage_dispatch_constraints(m, p, b; _n=_n)
				elseif b in p.s.storage.types.cold
					add_cold_thermal_storage_dispatch_constraints(m, p, b; _n=_n)
				elseif b in p.s.storage.types.hot
					add_hot_thermal_storage_dispatch_constraints(m, p, b; _n=_n)
				else
					throw(@error("Invalid storage does not fall in a thermal or electrical set"))
				end
            end
        end

        if any(max_kw->max_kw > 0, (p.s.storage.attr[b].max_kw for b in p.s.storage.types.elec))
            add_storage_sum_grid_constraints(m, p; _n=_n)
        end
    
        add_production_constraints(m, p; _n=_n)
    
        if !isempty(p.techs.all)
            add_tech_size_constraints(m, p; _n=_n)
            if !isempty(p.techs.no_curtail)
                add_no_curtail_constraints(m, p; _n=_n)
            end
        end
		
		if !isempty(p.techs.water_power)
			add_water_power_storage_constraints(m,p; _n=_n)
		end

		if "downstream_reservoir" in p.s.water_storage
			ex_name = "WaterStorageCapCosts"*_n
			m[Symbol(ex_name)] = @expression(m, p.third_party_factor * p.s.downstream_reservoir.cost_per_cubic_meter * m[Symbol("dvDownstreamReservoirCapacity"*_n)] )
		end
		
		if "upstream_reservoir" in p.s.water_storage
			add_to_expression!(m[Symbol("WaterStorageCapCosts"*_n)], p.third_party_factor * p.s.upstream_reservoir.cost_per_cubic_meter * m[Symbol("dvUpstreamReservoirCapacity"*_n)])
		end

		if "upstream_reservoir" in p.s.water_storage
			m[:ObjectivePenalties] += 0.0001 * sum(m[Symbol("dvSpillwayWaterFlow"*_n)][ts] for ts in p.time_steps) # minimize the water that is released in the spillway
		end

        add_elec_load_balance_constraints(m, p; _n=_n)
    
        if !isempty(p.s.electric_tariff.export_bins)
            add_export_constraints(m, p; _n=_n)
        end
    
        if !isempty(p.s.electric_tariff.monthly_demand_rates)
            add_monthly_peak_constraint(m, p; _n=_n)
        end
    
        if !isempty(p.s.electric_tariff.tou_demand_ratchet_time_steps)
            add_tou_peak_constraint(m, p; _n=_n)
        end

		if !(p.s.electric_utility.allow_simultaneous_export_import) & !isempty(p.s.electric_tariff.export_bins)
			add_simultaneous_export_import_constraint(m, p; _n=_n)
		end

        if p.s.electric_tariff.demand_lookback_percent > 0
            add_demand_lookback_constraints(m, p; _n=_n)
        end

        if !isempty(p.s.electric_tariff.coincpeak_periods)
            add_coincident_peak_charge_constraints(m, p; _n=_n)
        end
    
    end
end


function add_objective!(m::JuMP.AbstractModel, ps::AbstractVector{REoptInputs{T}}) where T <: AbstractScenario
	if !(any(p.s.settings.add_soc_incentive for p in ps))
		@objective(m, Min, sum(m[Symbol(string("Costs_", p.s.site.node))] for p in ps) + m[:ObjectivePenalties])
	else # Keep SOC high
		@objective(m, Min, sum(m[Symbol(string("Costs_", p.s.site.node))] for p in ps)
        - sum(sum(sum(m[Symbol(string("dvStoredEnergy_", p.s.site.node))][b, ts] 
            for ts in p.time_steps) for b in p.s.storage.types.elec) for p in ps) / (8760. / ps[1].hours_per_time_step) + m[:ObjectivePenalties])
	end  # TODO need to handle different hours_per_time_step?
	nothing
end


function run_reopt(m::JuMP.AbstractModel, ps::AbstractVector{REoptInputs{T}}) where T <: AbstractScenario

	build_reopt!(m, ps)

	add_objective!(m, ps)

	@info "Model built. Optimizing..."
	tstart = time()
	optimize!(m)
	opt_time = round(time() - tstart, digits=3)
	if termination_status(m) == MOI.TIME_LIMIT
		status = "timed-out"
    elseif termination_status(m) == MOI.OPTIMAL
        status = "optimal"
    else
        status = "not optimal"
        @warn "REopt solved with " termination_status(m), ", returning the model."
        return m
	end
	@info "REopt solved with " termination_status(m)
	@info "Solving took $(opt_time) seconds."
    
	tstart = time()
	results = reopt_results(m, ps)
	time_elapsed = time() - tstart
	@info "Results processing took $(round(time_elapsed, digits=3)) seconds."
	results["status"] = status
	results["solver_seconds"] = opt_time
	return results
end


function reopt_results(m::JuMP.AbstractModel, ps::AbstractVector{REoptInputs{T}}) where T <: AbstractScenario
	# TODO address Warning: The addition operator has been used on JuMP expressions a large number of times.
	results = Dict{Union{Int, String}, Any}()
	for p in ps
		results[p.s.site.node] = reopt_results(m, p; _n=string("_", p.s.site.node))
	end
	return results
end

